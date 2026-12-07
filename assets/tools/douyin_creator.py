"""Fetch Douyin works and their verified author. Cookies arrive only on stdin."""

import asyncio
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
import json
import logging
import re
import sys
from urllib.parse import parse_qs, urljoin, urlparse

_ALLOWED_INITIAL_HOSTS = {"v.douyin.com", "www.douyin.com", "www.iesdouyin.com"}
_ALLOWED_REDIRECT_HOSTS = {
    "v.douyin.com",
    "www.douyin.com",
    "www.iesdouyin.com",
    "iesdouyin.com",
    "m.douyin.com",
}
_WORK_ID_RE = re.compile(r"^\d{10,24}$")
_SEC_UID_RE = re.compile(r"^[A-Za-z0-9_.=-]{1,256}$")
_PATH_WORK_RE = re.compile(r"/(?:share/)?(?:video|note)/(\d{10,24})(?:/|$)")
_PATH_USER_RE = re.compile(r"/(?:share/)?user/([A-Za-z0-9_.=-]{1,256})(?:/|$)")


class RequestError(Exception):
    pass


def _valid_douyin_url(parsed, allowed_hosts):
    return (
        parsed.scheme == "https"
        and parsed.hostname in allowed_hosts
        and not parsed.username
        and not parsed.password
        and parsed.port in (None, 443)
    )


def extract_douyin_target(raw_url):
    parsed = urlparse(raw_url or "")
    if not _valid_douyin_url(parsed, _ALLOWED_REDIRECT_HOSTS):
        return None
    query = parse_qs(parsed.query)
    for key in ("modal_id", "vid"):
        for value in query.get(key) or []:
            candidate = value.strip()
            if _WORK_ID_RE.fullmatch(candidate):
                return ("work", candidate)
    if match := _PATH_WORK_RE.search(parsed.path):
        return ("work", match.group(1))
    if match := _PATH_USER_RE.search(parsed.path):
        return ("author", match.group(1))
    for value in query.get("sec_uid") or []:
        candidate = value.strip()
        if _SEC_UID_RE.fullmatch(candidate):
            return ("author", candidate)
    return None


async def resolve_douyin_target(raw_url, user_agent):
    import httpx

    parsed = urlparse(raw_url or "")
    if not _valid_douyin_url(parsed, _ALLOWED_INITIAL_HOSTS):
        raise RequestError("invalid_link")
    direct = extract_douyin_target(parsed.geturl())
    if direct is not None:
        return direct
    current = parsed.geturl()
    async with httpx.AsyncClient(
        follow_redirects=False,
        timeout=8,
        trust_env=False,
        headers={
            "User-Agent": user_agent or "Mozilla/5.0",
            "Referer": "https://www.douyin.com/",
        },
    ) as client:
        for _ in range(3):
            response = await client.get(current)
            if response.status_code in (301, 302, 303, 307, 308):
                location = response.headers.get("location")
                if not location:
                    break
                next_url = urljoin(current, location.strip())
                next_parsed = urlparse(next_url)
                if not _valid_douyin_url(next_parsed, _ALLOWED_REDIRECT_HOSTS):
                    raise RequestError("invalid_link")
                target = extract_douyin_target(next_url)
                if target is not None:
                    return target
                current = next_url
                continue
            break
    raise RequestError("invalid_link")


def image_url(image):
    if not isinstance(image, dict):
        return ""
    urls = image.get("url_list")
    for url in urls if isinstance(urls, list) else []:
        if isinstance(url, str) and url.startswith("https://"):
            return url
    return ""


def subtitle_url(video):
    cla = video.get("cla_info") or {}
    tracks = video.get("subtitle_infos") or cla.get("caption_infos") or []
    if isinstance(tracks, dict):
        tracks = [tracks]
    if not isinstance(tracks, list):
        return ""
    candidates = []
    for track in tracks:
        if not isinstance(track, dict):
            continue
        url = track.get("url") or track.get("subtitle_url") or image_url(track)
        if not isinstance(url, str) or not url.startswith("https://"):
            continue
        kind = str(track.get("format") or "").lower()
        if kind and kind not in {"webvtt", "vtt", "srt"}:
            continue
        language = str(track.get("language_code") or track.get("language") or "")
        candidates.append((not language.lower().startswith("zh"), url))
    return min(candidates, key=lambda item: item[0])[1] if candidates else ""


_PAGE_RETRY_DELAY = 1.2
_AUTH_ERROR_STATUS_CODES = {8, 2154, 10000}


def _is_explicit_auth_error(data):
    if not isinstance(data, dict):
        return False
    status_code = data.get("status_code")
    if status_code in _AUTH_ERROR_STATUS_CODES:
        return True
    status_msg = str(data.get("status_msg") or "")
    return "登录" in status_msg or "login" in status_msg.lower()


async def _fetch_post_page(handler, author_id, cursor, count):
    pages = handler.fetch_user_post_videos(author_id, max_cursor=cursor,
                                           page_counts=count, max_counts=count)
    try:
        page = await anext(pages, None)
    finally:
        await pages.aclose()
    data = page._to_raw() if page is not None else {}
    return data if isinstance(data, dict) else {}


def work_data(work, author_id, allow_coauthored=False):
    author = work.get("author") or {}
    is_publisher = author.get("sec_uid") == author_id
    creators = (work.get("cooperation_info") or {}).get("co_creators") or []
    is_coauthor = allow_coauthored and any(
        isinstance(creator, dict) and creator.get("sec_uid") == author_id
        for creator in creators
    )
    if not is_publisher and not is_coauthor:
        raise RequestError("author_mismatch")
    stats = work.get("statistics") or {}
    video = work.get("video") or {}
    images = work.get("images") or []
    cover = video.get("cover") or video.get("origin_cover")
    if not cover and images:
        cover = images[0]
    return {
        "id": str(work.get("aweme_id") or ""),
        "title": str(work.get("desc") or ""),
        "article_body": str(work.get("desc") or "") if images else "",
        "cover": image_url(cover),
        "images": [url for item in images if (url := image_url(item))],
        "media_url": (image_url(video.get("play_addr_h264")) or
                      image_url(video.get("play_addr"))) if not images else "",
        "subtitle_url": subtitle_url(video) if not images else "",
        "duration_ms": video.get("duration") or work.get("duration") or 0,
        "published_at": work.get("create_time") or 0,
        "pinned": work.get("is_top") in (1, "1"),
        "likes": stats.get("digg_count") or 0,
        "comments": stats.get("comment_count") or 0,
        "collects": stats.get("collect_count") or 0,
        "shares": stats.get("share_count") or 0,
        "publisher": str(author.get("nickname") or ""),
        "publisher_account_id": str(author.get("sec_uid") or ""),
        "coauthored": not is_publisher and is_coauthor,
    }


async def run(request):
    from f2.apps.douyin.handler import DouyinHandler

    cookies = request.get("cookie")
    if not isinstance(cookies, str) or not cookies or "\n" in cookies or "\r" in cookies:
        raise RequestError("auth_required")
    user_agent = request.get("user_agent") or "Mozilla/5.0"
    handler = DouyinHandler({
        "cookie": cookies,
        "headers": {
            "User-Agent": user_agent,
            "Referer": "https://www.douyin.com/",
        },
        "proxies": {"http://": None, "https://": None},
        "timeout": 8,
        "max_retries": 1,
        "enable_bark": False,
    })
    author_id = request.get("author_id")
    result = {}
    work_author = {}
    if author_id is not None:
        if not isinstance(author_id, str) or not _SEC_UID_RE.fullmatch(author_id):
            raise RequestError("invalid_link")
        if "work_id" in request:
            work_id = request["work_id"]
            if not isinstance(work_id, str) or not _WORK_ID_RE.fullmatch(work_id):
                raise RequestError("invalid_link")
            request["stage"] = "作品详情"
            detail = (await handler.fetch_one_video(work_id))._to_raw() or {}
            work = detail.get("aweme_detail") or {}
            if str(work.get("aweme_id")) != work_id:
                raise RequestError("empty_response")
            return work_data(work, author_id, allow_coauthored=True)
    else:
        request["stage"] = "短链解析"
        target_kind, target_id = await resolve_douyin_target(
            request.get("url") or "",
            user_agent,
        )
        if target_kind == "author":
            author_id = target_id
        else:
            work_id = target_id
            request["stage"] = "作品详情"
            detail = (await handler.fetch_one_video(work_id))._to_raw() or {}
            work = detail.get("aweme_detail") or {}
            work_author = work.get("author") or {}
            author_id = work_author.get("sec_uid")
            if str(work.get("aweme_id")) != str(work_id) or not author_id:
                raise RequestError("empty_response")
            result["work"] = work_data(work, author_id)
    cursor = request.get("cursor", 0)
    default_count = 12 if "work" in result else 20
    count = request.get("count", default_count)
    if type(cursor) is not int or cursor < 0 or type(count) is not int or not 1 <= count <= 20:
        raise RequestError("invalid_link")
    request["stage"] = "博主其他作品"
    data = await _fetch_post_page(handler, author_id, cursor, count)
    if "work" not in result and data.get("has_more") is None and not _is_explicit_auth_error(data):
        if _PAGE_RETRY_DELAY > 0:
            await asyncio.sleep(_PAGE_RETRY_DELAY)
        data = await _fetch_post_page(handler, author_id, cursor, count)
    posts = data.get("aweme_list") or []
    if "work" not in result and _is_explicit_auth_error(data):
        raise RequestError("auth_expired")
    if "work" not in result and data.get("has_more") is None:
        raise RequestError("rate_limited")
    next_cursor = data.get("max_cursor")
    if data.get("has_more") and (type(next_cursor) is not int or next_cursor < 0 or next_cursor == cursor):
        raise RequestError("parse_failed")
    result["next_cursor"] = next_cursor if data.get("has_more") else None
    result["posts"] = [work_data(item, author_id, allow_coauthored=True)
                       for item in (posts if "work" not in result else posts[:count])]
    if cursor == 0 or "work" in result or not result["posts"]:
        request["stage"] = "博主资料"
        profile = (await handler.fetch_user_profile(author_id))._to_raw() or {}
        user = profile.get("user") or {}
        if user.get("sec_uid") != author_id:
            raise RequestError("author_mismatch")
        raw_gender = user.get("gender")
        gender = "male" if raw_gender == 1 else "female" if raw_gender == 2 else ""
        result["author"] = {
            "id": author_id,
            "name": str(user.get("nickname") or ""),
            "bio": str(user.get("signature") or ""),
            "avatar": next((url for source in (user, work_author)
                            for key in ("avatar_thumb", "avatar_medium", "avatar_larger")
                            if (url := image_url(source.get(key)))), ""),
            "gender": gender,
            "followers": user.get("follower_count") or 0,
            "works": user.get("aweme_count") or 0,
        }
    else:
        result["author"] = {"id": author_id, "profile_complete": False}
    return result


def error_response(error, request):
    kind = type(error).__name__
    response = (getattr(error, "response", None) or
                getattr(error.__context__, "response", None))
    status = getattr(error, "status_code", None)
    if status is None:
        status = getattr(response, "status_code", None)
    categories = {
        "APIConnectionError": "connection_failed",
        "APINotFoundError": "not_found",
        "APIRateLimitError": "rate_limited",
        "APITimeoutError": "timeout",
        "APIUnauthorizedError": "auth_expired",
        "APIFilterError": "parse_failed",
        "APIResponseError": "empty_response",
        "ConnectError": "connection_failed",
        "NetworkError": "connection_failed",
        "ReadTimeout": "timeout",
        "ConnectTimeout": "timeout",
        "TimeoutException": "timeout",
    }
    if isinstance(error, RequestError):
        code = str(error)
    elif isinstance(error, (TimeoutError, asyncio.TimeoutError)):
        code = "timeout"
    elif status == 403:
        code = "forbidden"
    elif status == 429:
        code = "rate_limited"
    elif status in (502, 503, 504):
        code = "upstream_unavailable"
    else:
        code = categories.get(kind, "upstream_error")
    result = {
        "ok": False,
        "code": code,
        "kind": kind,
        "status": status if isinstance(status, int) else None,
        "stage": request.get("stage", "请求校验"),
    }
    retry_after = getattr(response, "headers", {}).get("Retry-After")
    if code == "rate_limited" and retry_after:
        retry_after = retry_after.strip()
        if retry_after.isascii() and retry_after.isdigit() and len(retry_after) <= 10:
            result["retry_after_seconds"] = int(retry_after)
        else:
            try:
                when = parsedate_to_datetime(retry_after)
                if when.tzinfo is None:
                    when = when.replace(tzinfo=timezone.utc)
                delay = (when - datetime.now(timezone.utc)).total_seconds()
                result["retry_after_seconds"] = max(0, int(delay + 1))
            except (TypeError, ValueError, OverflowError):
                pass
    return result


def main():
    output = sys.stdout
    sys.stdout = sys.stderr
    logging.disable(logging.CRITICAL)
    request = {}
    try:
        payload = sys.stdin.buffer.read(131073)
        if len(payload) > 131072:
            raise RequestError("invalid_request")
        decoded = json.loads(payload)
        if not isinstance(decoded, dict):
            raise RequestError("invalid_request")
        request = decoded
        result = asyncio.run(asyncio.wait_for(run(request), 45))
        response = {"ok": True, "data": result}
    except Exception as error:
        response = error_response(error, request)
    print(json.dumps(response, ensure_ascii=False), file=output, flush=True)


if __name__ == "__main__":
    main()
