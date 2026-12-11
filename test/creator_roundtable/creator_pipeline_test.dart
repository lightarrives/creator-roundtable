import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:creator_roundtable/pages/creator_roundtable/creator_roundtable_style.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_expert_workflow.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_graph_topics.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_subtitles.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/douyin_creator_service.dart';

void main() {
  test('模型回复解析失败保留原文并区分中断和顶层类型', () {
    for (final (body, reason) in [
      ('{"methods": [', 'JSON 在结束前就中断了'),
      ('这里是说明\n{"methods": []}', '第 1 个字符'),
      ('[{"methods": []}]', '最外层是数组'),
    ]) {
      expect(
        () => decodeCreatorOutput(body),
        throwsA(
          isA<CreatorResponseParseException>()
              .having((error) => error.details['body'], '原文', body)
              .having(
                (error) => error.details['reason'],
                '原因',
                contains(reason),
              )
              .having((error) => error.details['truncated'], '截断', isFalse),
        ),
      );
    }
    final longBody = List.filled(65537, '文').join();
    expect(
      () => decodeCreatorOutput(longBody),
      throwsA(
        isA<CreatorResponseParseException>()
            .having(
              (error) => error.details['body'],
              '原文',
              longBody.substring(0, 65536),
            )
            .having((error) => error.details['truncated'], '截断', isTrue),
      ),
    );
  });

  test('知识更新只在原文或来源锚点变化时提交', () {
    final refs = <Map<String, Object>>[
      {'id': 'work-1:1:0', 'text': '原文甲'},
      {'id': 'work-2:1:0', 'text': '原文乙'},
    ];
    final published = jsonEncode(refs);
    expect(
        creatorEvidenceHasChanged(refs.reversed.toList(), published), isFalse);
    expect(creatorEvidenceHasChanged([refs.first], published), isTrue);
    expect(
        creatorEvidenceHasChanged([
          refs.first,
          {'id': 'work-2:2:0', 'text': '原文乙'},
        ], published),
        isTrue);
    expect(
        creatorEvidenceHasChanged([
          refs.first,
          {'id': 'work-2:1:0', 'text': '正文更新'},
        ], published),
        isTrue);
  });
  test('抖音分享文案支持转义分隔符并继续拒绝外部域名或多条链接', () {
    const canonical = 'https://v.douyin.com/QSOW49trZuA/';
    for (final input in [
      canonical,
      r'前缀 https\://v.douyin.com/QSOW49trZuA/。 复制打开抖音',
      r'前缀 https:\/\/v.douyin.com/QSOW49trZuA/。 复制打开抖音',
    ]) {
      expect(DouyinCreatorService.normalizeLink(input), canonical);
    }
    for (final invalid in [
      r'https\://another.example/QSOW49trZuA/',
      '$canonical $canonical',
      'https://www.douyin.com/jingxuan?modal_id=abc',
    ]) {
      expect(() => DouyinCreatorService.normalizeLink(invalid),
          throwsA(isA<DouyinCreatorException>()));
    }
    for (final modalInput in [
      'https://www.douyin.com/jingxuan?modal_id=7704140787852715762',
      'https://www.douyin.com/discover?tab=1&modal_id=7704140787852715762',
      'https://www.douyin.com/user/MS4wLjABAAAA123?modal_id=7704140787852715762',
    ]) {
      expect(
        DouyinCreatorService.normalizeLink(modalInput),
        'https://www.douyin.com/video/7704140787852715762',
      );
    }
  });

  test('仅明确的抖音授权错误需要重新登录', () {
    for (final code in ['auth_required', 'auth_expired']) {
      expect(DouyinCreatorException('登录失效', code: code).requiresLogin, isTrue);
    }
    for (final code in [
      'forbidden',
      'rate_limited',
      'connection_failed',
      null
    ]) {
      expect(DouyinCreatorException('读取失败', code: code).requiresLogin, isFalse);
    }
  });
  test('新版相同方法沿用编号，合并当前证据并排除过期证据', () {
    Map<String, Object> method(String id, String limits, List<String> refs) => {
          'id': id,
          'problem': '确认试点范围',
          'applies_when': '有真实预算',
          'limits': limits,
          'steps': [
            {'action': '核对发票', 'evidence_ids': refs}
          ],
        };
    final updated = mergePublishedCreatorMethods(
      current: [
        method('new', '需预算负责人在场', ['new-source']),
        method('distinct', '可先由项目经理确认', ['new-source']),
      ],
      evidence: [
        {'id': 'new-source'},
        {'id': 'unchanged-source', 'text': '同一内容'},
        {'id': 'overwritten-source', 'text': '不同的新内容'},
      ],
      published: {
        'evidence': jsonEncode([
          {'id': 'unchanged-source', 'text': '同一内容'},
          {'id': 'overwritten-source', 'text': '较早的内容'},
        ]),
        'content': jsonEncode({
          'methods': [
            method('original', '需预算负责人在场',
                ['unchanged-source', 'overwritten-source', 'obsolete']),
          ],
        }),
      },
    );
    expect(updated.map((item) => item['id']), ['original', 'distinct']);
    expect(((updated.first['steps'] as List).single as Map)['evidence_ids'],
        ['new-source', 'unchanged-source']);
  });

  test('同义方法沿用方法和图谱主题标识，合并现行证据，条件冲突独立', () async {
    Map<String, Object> method(
            String id, String action, String limits, List<String> refs) =>
        {
          'id': id,
          'problem': '确定试点预算',
          'applies_when': '已有预计成本',
          'limits': limits,
          'steps': [
            {'action': action, 'evidence_ids': refs},
          ],
        };
    final original = method(
        'original', '核对客户已发生费用', '必须由预算负责人确认', ['verified', 'superseded']);
    final paraphrase =
        method('rewritten', '检查客户实际支出', '需要预算负责人确认', ['new-source']);
    final conflict =
        method('conflict', '不得先核对客户支出', '不要找预算负责人', ['conflict-source']);
    final evidence = <Map<String, Object>>[
      {'id': 'verified', 'text': '先核对支出'},
      {'id': 'new-source', 'text': '查验实际费用'},
      {'id': 'conflict-source', 'text': '无须查询支出，预算负责人不必参与'},
    ];
    final previous = {
      'evidence': jsonEncode([evidence.first]),
      'content': jsonEncode({
        'methods': [original],
        'graph_topics': [
          {
            'id': 'topic-budget',
            'title': '试点预算验证',
            'meaning': '核对试点预算和历史成本',
            'method_id': 'original',
            'fingerprint': 'previous',
            'evidence_ids': ['verified', 'superseded'],
          },
        ],
      }),
    };

    final result = await reconcilePublishedCreatorMethods(
      current: [paraphrase, conflict],
      evidence: evidence,
      published: previous,
      complete: (prompt, payload) async {
        expect(prompt, contains('停止边界'));
        expect((payload as Map)['method_comparisons'], hasLength(2));
        return jsonEncode({
          'equivalent_methods': [
            {'current_id': 'rewritten', 'previous_id': 'original'},
            {'current_id': 'conflict', 'previous_id': 'other-author'},
          ],
        });
      },
    );
    expect(result.map((method) => method['id']), ['original', 'conflict']);
    expect(((result.first['steps'] as List).single as Map)['evidence_ids'],
        ['new-source', 'verified']);
    expect(jsonDecode(previous['content']!)['methods'].single, original);
    final topics = await buildCreatorGraphTopics(
      methods: result,
      evidence: evidence,
      published: [previous],
      previous: previous,
      preserveReconciledTopics: true,
      complete: (_, payload) async {
        final pending = ((payload as Map)['methods'] as List).single as Map;
        expect(pending['method']['id'], 'conflict');
        return jsonEncode({
          'memberships': [
            {
              'method_id': 'conflict',
              'title': '免查询预算的情形',
              'meaning': '该做法不要求核对历史支出',
              'evidence_ids': ['conflict-source'],
            },
          ],
        });
      },
    );
    expect(topics.first['id'], 'topic-budget');
    expect(topics.first['evidence_ids'], ['new-source', 'verified']);
    expect(topics.last['id'], isNot('topic-budget'));

    final ambiguous = await reconcilePublishedCreatorMethods(
      current: [paraphrase, conflict],
      evidence: evidence,
      published: previous,
      complete: (_, __) async => jsonEncode({
        'equivalent_methods': [
          {'current_id': 'rewritten', 'previous_id': 'original'},
          {'current_id': 'conflict', 'previous_id': 'original'},
        ],
      }),
    );
    expect(ambiguous.map((method) => method['id']), ['rewritten', 'conflict']);
  });

  test('中断后从原证据检查点继续，已复核的批次不会再调用模型', () async {
    final evidence = List.generate(
        2,
        (i) => <String, Object>{
              'id': 'e$i',
              'text': List.filled(13000, '文').join(),
            });
    final original = <String, Object>{
      'id': 'method-old',
      'problem': '已复核的方法',
    };
    final seen = <int>[];
    final result = await buildCreatorMethods(
      evidence,
      (_, batch) async {
        expect((batch as List).single['id'], 'e1');
        return '{"methods":[]}';
      },
      resumeOffset: 1,
      resumeBatch: 1,
      acceptedMethods: [original],
      onCheckpoint: (offset, batch, methods) async {
        expect(batch, 2);
        expect(methods, [original]);
        seen.add(offset);
      },
    );
    expect(seen, [2]);
    expect(result, [original]);
  });

  test('已扫描全部证据但未提炼出方法时，重试会从头重新提取而非空转失败', () async {
    final evidence = <Map<String, Object>>[
      {'id': 'e0', 'text': '先核对已有支出，再确定试点范围。'},
    ];
    final batches = <int>[];
    var calls = 0;
    final result = await buildCreatorMethods(
      evidence,
      (_, input) async {
        calls++;
        if (input is List) {
          return jsonEncode({
            'methods': [
              {
                'problem': '确认试点范围',
                'applies_when': '已有历史支出',
                'limits': '仅适用于试点阶段',
                'steps': [
                  {
                    'action': '先核对已有支出',
                    'evidence_ids': ['e0'],
                  },
                ],
              },
            ],
          });
        }
        return '{"supported":[0]}';
      },
      resumeOffset: 1,
      resumeBatch: 1,
      acceptedMethods: const [],
      onBatch: (current, total) {
        expect(total, 1);
        batches.add(current);
      },
    );
    expect(calls, 2);
    expect(batches, [1]);
    expect(result.single['problem'], '确认试点范围');
  });

  test('复核返回字符串下标、1起始下标、布尔掩码或带说明文本时自动容错', () async {
    final evidence = <Map<String, Object>>[
      {'id': 'e0', 'text': '先核对已有支出，再确定试点范围。'},
    ];
    final twoMethods = {
      'methods': [
        {
          'problem': '方法甲',
          'applies_when': '条件甲',
          'limits': '边界甲',
          'steps': [
            {
              'action': '动作甲',
              'evidence_ids': ['e0']
            }
          ],
        },
        {
          'problem': '方法乙',
          'applies_when': '条件乙',
          'limits': '边界乙',
          'steps': [
            {
              'action': '动作乙',
              'evidence_ids': ['e0']
            }
          ],
        },
      ],
    };
    for (final reviewReply in [
      '{"supported":["0","1"]}',
      '{"supported":[1,2]}',
      '{"supported":[true,true]}',
      '{"supported":[{"index":0},{"index":1}]}',
      '复核完成，结果如下：\n```json\n{"supported":[0, 1, 99]}\n```',
    ]) {
      final result = await buildCreatorMethods(
        evidence,
        (_, input) async =>
            input is List ? jsonEncode(twoMethods) : reviewReply,
      );
      expect(result.map((m) => m['problem']), ['方法甲', '方法乙']);
    }
  });

  test('复核首次格式无效时自动重试一次；多批次中单批持续异常不阻塞已通过方法发布', () async {
    final evidence = List.generate(
      2,
      (i) => <String, Object>{
        'id': 'e$i',
        'text': List.filled(13000, '文').join(),
      },
    );
    var batch1ReviewAttempts = 0;
    final result = await buildCreatorMethods(evidence, (_, input) async {
      if (input is List) {
        final id = input.single['id'] as String;
        return jsonEncode({
          'methods': [
            {
              'problem': '方法-$id',
              'applies_when': '条件',
              'limits': '边界',
              'steps': [
                {
                  'action': '动作',
                  'evidence_ids': [id]
                }
              ],
            }
          ],
        });
      }
      final batchEvidence = (input as Map)['evidence'] as List;
      final id = batchEvidence.single['id'] as String;
      if (id == 'e0') {
        batch1ReviewAttempts++;
        return batch1ReviewAttempts == 1 ? '不是合法 JSON' : '{"supported":[0]}';
      }
      return '{"bad_key": "invalid"}';
    });
    expect(batch1ReviewAttempts, 2);
    expect(result.single['problem'], '方法-e0');
  });

  test('续蒸区分已复核空结果和失败批次', () async {
    final evidence = [
      for (final i in [1, 2])
        <String, Object>{
          'id': 'e$i',
          'work_id': 'w$i',
          'text': '原始证据 $i',
        },
    ];
    var completed = <int>[];
    await expectLater(
        buildCreatorMethods(
            evidence,
            (_, input) async {
              final id = ((input as List).single as Map)['id'];
              return id == 'e1' ? '{"methods":[]}' : '格式无效';
            },
            requireComplete: true,
            onCheckpointProgress: (_, __, ___, groups) async {
              completed = groups;
            }),
        throwsA(isA<CreatorWorkflowException>()));
    expect(completed, [0]);
    final requested = <String>[];
    final methods = await buildCreatorMethods(evidence, (_, input) async {
      if (input is Map) return '{"supported":[0]}';
      final id = ((input as List).single as Map)['id'] as String;
      requested.add(id);
      return jsonEncode({
        'methods': [
          {
            'problem': '检查资料',
            'steps': [
              {
                'action': '核对原始证据',
                'evidence_ids': [id]
              }
            ]
          },
        ]
      });
    }, requireComplete: true, completedGroups: completed.toSet());
    expect(requested, ['e2']);
    expect(methods.single['problem'], '检查资料');
  });

  test('模型网络层重试最多 3 次，不可重试或已取消时立即停止', () async {
    var attempts = 0;
    final delays = <Duration>[];
    final ok = await runCreatorWithRetry<String>(
      () async {
        attempts++;
        if (attempts < 3) throw StateError('transient');
        return 'ok';
      },
      maxAttempts: 3,
      wait: (delay) async => delays.add(delay),
    );
    expect(ok, 'ok');
    expect(attempts, 3);
    expect(delays, hasLength(2));

    var nonRetryableAttempts = 0;
    await expectLater(
      runCreatorWithRetry<String>(
        () async {
          nonRetryableAttempts++;
          throw StateError('fatal');
        },
        maxAttempts: 3,
        shouldRetry: (_) => false,
        wait: (_) async {},
      ),
      throwsA(isA<StateError>()),
    );
    expect(nonRetryableAttempts, 1);

    var cancelledAttempts = 0;
    var cancelled = false;
    await expectLater(
      runCreatorWithRetry<String>(
        () async {
          cancelledAttempts++;
          cancelled = true;
          throw StateError('stopped');
        },
        maxAttempts: 3,
        isCancelled: () => cancelled,
        wait: (_) async {},
      ),
      throwsA(isA<StateError>()),
    );
    expect(cancelledAttempts, 1);
  });

  test('提炼结果缺少适用条件或边界时自动补默认值，复核第 3 次仍可恢复', () async {
    final evidence = <Map<String, Object>>[
      {'id': 'e0', 'text': '先明确目标受众，再写脚本开头。'},
    ];
    var reviewCalls = 0;
    final result = await buildCreatorMethods(evidence, (_, input) async {
      if (input is List) {
        return jsonEncode({
          'methods': [
            {
              'problem': '写短视频脚本开头',
              'applies_when': '',
              'limits': null,
              'steps': [
                {
                  'action': '先明确目标受众再写开头',
                  'evidence_ids': ['e0'],
                }
              ],
            },
          ],
        });
      }
      reviewCalls++;
      return reviewCalls < 3 ? '格式错误' : '{"supported":[0]}';
    });
    expect(reviewCalls, 3);
    expect(result.single['problem'], '写短视频脚本开头');
    expect(result.single['applies_when'], '按原文所述场景适用');
    expect(result.single['limits'], '原文未说明额外边界');
  });
  test('问候和身份介绍按所选专家回复，实质问题仍查证据', () {
    final experts = [
      {'id': 'a', 'name': '卡车生活', 'version': 2},
      {'id': 'b', 'name': '运输研究', 'version': 1},
    ];
    for (final message in [
      '你好！',
      '大家好！',
      '我想认识你们',
      '可以先了解一下各位吗？',
      '你是谁？',
      'HELLO',
      '介绍一下自己。',
      '你们介绍下自己吧',
      '请各位分别自我介绍一下。',
      '你介绍下你自己？'
    ]) {
      final replies = roundtableIntroduction(message, experts)!;
      expect(replies, hasLength(2));
      expect(replies.first['expert'], experts.first);
      expect(replies.first['text'], contains('「卡车生活」的 AI 圆桌专家'));
      expect(replies.last['text'], contains('「运输研究」'));
      expect(replies.every((reply) => (reply['evidence'] as List).isEmpty),
          isTrue);
    }
    expect(roundtableIntroduction('你好，请分析运价。', experts), isNull);
    expect(roundtableIntroduction('大家好，请分析运价。', experts), isNull);
    expect(roundtableIntroduction('我想认识你们，请分析运价。', experts), isNull);
    expect(roundtableIntroduction('我想了解你们对运价的看法。', experts), isNull);
    expect(roundtableIntroduction('你们介绍下自己吧，再分析运价。', experts), isNull);
    expect(roundtableIntroduction('介绍一下你们对运价的看法。', experts), isNull);
    expect(roundtableIntroduction('你是谁推荐的？', experts), isNull);
  });

  test('roundtable rejects invented citations and keeps independent replies',
      () async {
    final cue = {'id': 'work:2:0', 'text': '预算需要核对'};
    final expert = {
      'id': 'expert',
      'name': '预算专家',
      'version': 2,
      'content': '{"methods":[]}',
      'evidence': jsonEncode([cue]),
    };
    final first = await answerCreatorRoundtable(
        question: '预算',
        experts: [expert],
        complete: (_, __) async => jsonEncode({
              'points': [
                {
                  'text': '核对预算',
                  'evidence_ids': ['work:2:0']
                },
                {
                  'text': '编造的内容',
                  'evidence_ids': ['unseen']
                },
              ]
            }));
    expect(first.single['text'], '核对预算 [1]');
    expect(first.single['evidence'], [cue]);
    final fallback = await answerCreatorRoundtable(
        question: '预算',
        experts: [expert],
        complete: (_, __) async =>
            '{"points":[{"text":"未知","evidence_ids":["missing"]}]}');
    expect(fallback.single['evidence'], isEmpty);
    expect(fallback.single['text'], contains('没有足够依据'));
  });
  test('expert methods must cite known evidence and pass independent review',
      () async {
    final evidence = <Map<String, Object>>[
      {'id': 'source:1:0', 'text': '先核对已有支出，再找预算负责人。'},
    ];
    final method = {
      'problem': '核对预算',
      'applies_when': '已有支出',
      'limits': '仅核对已发生支出',
      'steps': [
        {
          'action': '核对已有支出',
          'evidence_ids': ['source:1:0']
        },
      ],
    };
    var calls = 0;
    final result = await buildCreatorMethods(evidence, (_, input) async {
      calls++;
      if (calls == 1) {
        return jsonEncode({
          'methods': [method]
        });
      }
      expect((input as Map)['evidence'], evidence);
      return '{"supported":[0]}';
    });
    expect(calls, 2);
    expect(result.single['problem'], '核对预算');
    expect(result.single['id'], isNotEmpty);
    await expectLater(
        buildCreatorMethods(
            evidence,
            (_, input) async => input is List
                ? jsonEncode({
                    'methods': [method]
                  })
                : '{"supported":[]}'),
        throwsA(isA<CreatorWorkflowException>()));
    await expectLater(
        buildCreatorMethods(evidence, (_, input) async {
          expect(input, isA<List>());
          return jsonEncode({
            'methods': [
              {
                ...method,
                'steps': [
                  {
                    'action': '无依据动作',
                    'evidence_ids': ['unknown']
                  }
                ]
              },
            ]
          });
        }),
        throwsA(isA<CreatorWorkflowException>()));
  });
  test('creatorEvidence records work titles and hydrateEvidenceTitles backfills missing ones',
      () {
    final works = [
      {
        'id': 'w1',
        'title': '  预算复核三步法  ',
        'source_version': 2,
        'source_url': 'https://www.douyin.com/video/123',
        'metadata': jsonEncode({
          'transcript_cues': [
            {'start_ms': 15620, 'end_ms': 20100, 'text': '逐字稿句子一'},
          ],
          'images': ['img0.png'],
          'image_ocr': {
            '0': {'image': 'img0.png', 'text': '图上文字'},
          },
          'article_body': '正文段落',
        }),
      },
    ];
    final evidence = creatorEvidence(works);
    expect(evidence, hasLength(3));
    expect(evidence.every((e) => e['title'] == '预算复核三步法'), isTrue);

    final legacyJson = jsonEncode([
      {'id': 'w1:2:0', 'work_id': 'w1', 'text': '逐字稿句子一'},
      {'id': 'other', 'work_id': 'w2', 'text': '无标题作品'},
    ]);
    expect(evidenceNeedsTitleHydration(legacyJson), isTrue);
    expect(evidenceNeedsTitleHydration(jsonEncode(evidence)), isFalse);
    final hydrated = jsonDecode(
      hydrateEvidenceTitles(legacyJson, creatorWorkTitleMap(works)),
    ) as List;
    expect(hydrated[0]['title'], '预算复核三步法');
    expect((hydrated[1] as Map).containsKey('title'), isFalse);
  });

  test('SRT and WebVTT preserve time ranges and cue text', () {
    final srt = parseCreatorSubtitles(
        '\uFEFF1\r\n00:00:01,020 --> 00:00:04,100\r\n第一行\r\n第二行\r\n');
    expect(srt.single, (startMs: 1020, endMs: 4100, text: '第一行\n第二行'));
    final vtt = parseCreatorSubtitles(
        'WEBVTT\n\nNOTE comment\n\ncue\n00:00.400 --> 00:01.500 align:start\n你好');
    expect(vtt.single, (startMs: 400, endMs: 1500, text: '你好'));
    expect(creatorTimecode(3601020), '01:00:01.020');
    final zeroDuration = parseCreatorSubtitles(
        '38\n00:00:56,200 --> 00:00:56,200\n所以画不好的\n');
    expect(zeroDuration.single, (startMs: 56200, endMs: 56200, text: '所以画不好的'));
  });

  test('invalid, empty or reversed cues are rejected', () {
    for (final source in ['', 'WEBVTT', '00:02.000 --> 00:01.000\n无效']) {
      expect(() => parseCreatorSubtitles(source), throwsFormatException);
    }
  });

  Map<String, dynamic> page(
          String authorId, List<Map<String, dynamic>> works, int? next) =>
      {
        'author': <String, dynamic>{'id': authorId},
        'posts': works,
        'next_cursor': next,
      };

  test('older pinned posts do not count towards the requested latest works',
      () async {
    final result = await collectDouyinWorks(
      authorId: 'author',
      latest: 2,
      fetch: (cursor, count) async => cursor == 0
          ? page(
              'author',
              [
                {'id': 'pinned', 'published_at': 1, 'pinned': true},
                {'id': 'a', 'published_at': 4}
              ],
              3)
          : page(
              'author',
              [
                {'id': 'a', 'published_at': 4},
                {'id': 'b', 'published_at': 5}
              ],
              null),
    );
    expect(result.works.map((work) => work['id']), ['b', 'a']);
  });

  test('latest four requests four and stops when the response has four',
      () async {
    final visited = <(int, int)>[];
    Map<String, Object?>? saved;
    final result = await collectDouyinWorks(
      authorId: 'author',
      latest: 4,
      fetch: (cursor, count) async {
        visited.add((cursor, count));
        return page(
            'author',
            [
              for (var index = 0; index < count; index++)
                {'id': 'work-$index', 'published_at': 10 - index},
            ],
            123);
      },
      onPage: (progress) async => saved = progress,
    );
    expect(visited, [(0, 4)]);
    expect(result.works.map((work) => work['id']),
        ['work-0', 'work-1', 'work-2', 'work-3']);
    expect(saved!['next_cursor'], isNull);
  });

  test('latest requests only the remainder after an old pinned result',
      () async {
    final visited = <(int, int)>[];
    final result = await collectDouyinWorks(
      authorId: 'author',
      latest: 2,
      fetch: (cursor, count) async {
        visited.add((cursor, count));
        return cursor == 0
            ? page(
                'author',
                [
                  {'id': 'old', 'published_at': 1, 'pinned': true},
                  {'id': 'a', 'published_at': 10},
                ],
                8)
            : page(
                'author',
                [
                  {'id': 'b', 'published_at': 9}
                ],
                7);
      },
    );
    expect(visited, [(0, 2), (8, 1)]);
    expect(result.works.map((work) => work['id']), ['a', 'b']);
  });

  test('latest resumes from collected work without scanning another page',
      () async {
    final work = {'id': 'a', 'published_at': 10};
    final restored = await collectDouyinWorks(
      authorId: 'author',
      latest: 1,
      checkpoint: {
        'author_id': 'author',
        'next_cursor': 8,
        'cursors': [0],
        'works': {'a': 10},
      },
      archivedAuthor: {'id': 'author'},
      fetch: (_, __) async => throw StateError('the range is already complete'),
      restoreWork: (_) async => work,
    );
    expect(restored.works, [work]);
  });

  test('pagination resumes only unread pages and reloads selected details',
      () async {
    Map<String, Object?>? saved;
    final original = {'id': 'first', 'published_at': 4, 'media_url': 'signed'};
    await expectLater(
      collectDouyinWorks(
        authorId: 'author',
        latest: 2,
        fetch: (cursor, count) async {
          if (cursor == 0) {
            return page(
                'author',
                [
                  original,
                  {'id': 'skipped', 'published_at': 1, 'pinned': true},
                ],
                3);
          }
          throw const DouyinCreatorException('连接中断');
        },
        onPage: (progress) async => saved = progress,
      ),
      throwsA(isA<DouyinCreatorException>()),
    );
    expect(saved, {
      'author_id': 'author',
      'next_cursor': 3,
      'cursors': [0],
      'pinned_ids': ['skipped'],
      'works': {'first': 4, 'skipped': 1},
    });
    final visited = <int>[];
    final reloaded = <String>[];
    final result = await collectDouyinWorks(
      authorId: 'author',
      latest: 2,
      checkpoint: saved,
      archivedAuthor: {'id': 'author'},
      fetch: (cursor, count) async {
        visited.add(cursor);
        expect(count, 1);
        return page(
            'author',
            [
              original,
              {'id': 'second', 'published_at': 5},
            ],
            null);
      },
      restoreWork: (id) async {
        reloaded.add(id);
        return {...original, 'media_url': 'renewed'};
      },
    );
    expect(visited, [3]);
    expect(reloaded, ['first']);
    expect(result.works.map((work) => work['id']), ['second', 'first']);
    expect(result.works.last['media_url'], 'renewed');
  });

  test('resumed pages can reuse the archived author profile', () async {
    final archived = {'id': 'author', 'name': '现有博主', 'avatar': 'example'};
    final result = await collectDouyinWorks(
      authorId: 'author',
      checkpoint: {
        'author_id': 'author',
        'next_cursor': 3,
        'cursors': [0],
        'works': <String, int>{},
      },
      archivedAuthor: archived,
      restoreWork: (_) async => throw StateError('no earlier posts'),
      fetch: (cursor, count) async {
        expect(cursor, 3);
        return {
          ...page(
              'author',
              [
                {'id': 'b', 'published_at': 2}
              ],
              null),
          'author': {'id': 'author', 'profile_complete': false},
        };
      },
    );
    expect(result.author, archived);
    expect(result.works.single['id'], 'b');
  });

  test('a new sync requires an authoritative author profile on page one',
      () async {
    await expectLater(
      collectDouyinWorks(
        authorId: 'author',
        archivedAuthor: {'id': 'author', 'name': '现有博主'},
        fetch: (_, __) async => {
          ...page(
              'author',
              [
                {'id': 'a', 'published_at': 1}
              ],
              null),
          'author': {'id': 'author', 'profile_complete': false},
        },
      ),
      throwsA(isA<DouyinCreatorException>()),
    );
  });

  test('finished page checkpoint only reloads details and checks identity',
      () async {
    final checkpoint = {
      'author_id': 'author',
      'next_cursor': null,
      'cursors': [0],
      'works': {'first': 4},
    };
    await expectLater(
      collectDouyinWorks(
        authorId: 'author',
        checkpoint: checkpoint,
        archivedAuthor: {'id': 'author'},
        fetch: (_, __) async => throw StateError('no pages should be fetched'),
        restoreWork: (_) async => {'id': 'other'},
      ),
      throwsA(isA<DouyinCreatorException>()),
    );
  });

  test('pagination rejects duplicate cursor and wrong author', () async {
    for (final fetch in [
      (int cursor, int count) async => page('author', [], cursor),
      (int cursor, int count) async => page('someone-else', [], null),
    ]) {
      await expectLater(collectDouyinWorks(authorId: 'author', fetch: fetch),
          throwsA(isA<DouyinCreatorException>()));
    }
  });

  test('支持博主主页分享文案及 iesdouyin 主页直链规范化', () {
    const shareText =
        '7- 长按复制此条消息，打开抖音搜索，查看TA的更多作品。 https://v.douyin.com/VJEKll0I_Co/ 5@7.com :9pm';
    expect(
      DouyinCreatorService.normalizeLink(shareText),
      'https://v.douyin.com/VJEKll0I_Co/',
    );
    const iesProfile =
        'https://www.iesdouyin.com/share/user/MS4wLjABAAAA9mmcPZPaFIqlaHXNroR0LZ2fzmQIgqEg8dk9StS-YYM?from_ssr=1&sec_uid=MS4wLjABAAAA9mmcPZPaFIqlaHXNroR0LZ2fzmQIgqEg8dk9StS-YYM';
    expect(
      DouyinCreatorService.normalizeLink(iesProfile),
      'https://www.douyin.com/user/MS4wLjABAAAA9mmcPZPaFIqlaHXNroR0LZ2fzmQIgqEg8dk9StS-YYM',
    );
  });

  test('防风控随机休眠在普通页与每 5 页冷却区间内波动', () {
    for (var page = 1; page <= 10; page++) {
      final delay = douyinAntiBanPageDelay(page);
      if (page % 5 == 0) {
        expect(delay.inMilliseconds, inInclusiveRange(15000, 28000));
      } else {
        expect(delay.inMilliseconds, inInclusiveRange(4000, 8000));
      }
    }
    for (var i = 0; i < 10; i++) {
      expect(
        douyinAntiBanMediaDelay().inMilliseconds,
        inInclusiveRange(600, 1600),
      );
    }
  });

  test('逐页落库模式记录断点并在页间休眠，续传时不再逐条回拉旧作品', () async {
    final savedBatches = <List<String>>[];
    final pausedPages = <int>[];
    Map<String, Object?>? checkpoint;
    await expectLater(
      collectDouyinWorks(
        authorId: 'author',
        fetch: (cursor, count) async {
          if (cursor == 0) {
            return page('author', [{'id': '100000000001', 'published_at': 10}], 20);
          }
          if (cursor == 20) {
            return page('author', [{'id': '100000000002', 'published_at': 9}], 40);
          }
          throw const DouyinCreatorException('触发限流', code: 'rate_limited');
        },
        onPageWorks: (_, works) async =>
            savedBatches.add([for (final w in works) w['id'] as String]),
        onPage: (cp) async => checkpoint = cp,
        pageDelay: (_) => const Duration(milliseconds: 5),
        onPause: (_, completedPages) async => pausedPages.add(completedPages),
      ),
      throwsA(isA<DouyinCreatorException>()),
    );
    expect(savedBatches, [
      ['100000000001'],
      ['100000000002'],
    ]);
    expect(pausedPages, [1, 2]);
    expect(checkpoint?['persisted'], isTrue);
    expect(checkpoint?['next_cursor'], 40);

    final resumedBatches = <List<String>>[];
    final resumed = await collectDouyinWorks(
      authorId: 'author',
      checkpoint: checkpoint,
      archivedAuthor: {'id': 'author'},
      fetch: (cursor, count) async {
        expect(cursor, 40);
        return page('author', [{'id': '100000000003', 'published_at': 8}], null);
      },
      onPageWorks: (_, works) async =>
          resumedBatches.add([for (final w in works) w['id'] as String]),
      restoreWork: (_) async => throw StateError('已落库作品不应逐条回拉'),
    );
    expect(resumedBatches, [
      ['100000000003'],
    ]);
    expect(resumed.works.map((w) => w['id']), ['100000000003']);
  });

  test('限量同步不触发逐页落库，续传可按需补拉缺失媒体的已落库作品', () async {
    var pageWorksCalled = false;
    final limited = await collectDouyinWorks(
      authorId: 'author',
      latest: 1,
      fetch: (cursor, count) async => page(
        'author',
        [
          {'id': '100000000002', 'published_at': 20},
          {'id': '100000000001', 'published_at': 10},
        ],
        null,
      ),
      onPageWorks: (_, __) async => pageWorksCalled = true,
    );
    expect(pageWorksCalled, isFalse);
    expect(limited.works.map((w) => w['id']), ['100000000002']);

    final restoredIds = <String>[];
    final resumed = await collectDouyinWorks(
      authorId: 'author',
      checkpoint: {
        'author_id': 'author',
        'next_cursor': 20,
        'cursors': [0],
        'persisted': true,
        'works': {
          '100000000001': 10,
          '100000000002': 9,
        },
      },
      archivedAuthor: {'id': 'author'},
      fetch: (cursor, count) async =>
          page('author', [{'id': '100000000003', 'published_at': 8}], null),
      onPageWorks: (_, __) async {},
      shouldRestorePersistedWork: (id) => id == '100000000002',
      restoreWork: (id) async {
        restoredIds.add(id);
        return {'id': id, 'published_at': 9, 'media_url': 'https://cdn/$id.mp4'};
      },
    );
    expect(restoredIds, ['100000000002']);
    expect(resumed.works.map((w) => w['id']), ['100000000002', '100000000003']);
  });

  group('distillation structured output self-healing', () {
    test('strips <think> decoys and repairs trailing commas and raw newlines',
        () {
      const output = '''
<think>
草稿示例：{"methods":[{"problem":"思考草稿"}]}
这里还有不成对的引号 " 和括号 {
</think>
说明文字如下：
```json
{
  "methods": [
    {
      "problem": "定位核心问题",
      "applies_when": "第一行
第二行",
      "limits": "仅作参考",
      "steps": [
        {
          "action": "先看证据",
          "evidence_ids": ["e0",],
        },
      ],
    },
  ],
}
```
''';
      final decoded = decodeCreatorOutputLenient(output);
      final methods = decoded['methods'] as List;
      expect(methods, hasLength(1));
      expect((methods.single as Map)['problem'], '定位核心问题');
      expect((methods.single as Map)['applies_when'], '第一行\n第二行');
    });

    test('accepts top-level JSON array in buildCreatorMethods', () async {
      final evidence = <Map<String, Object>>[
        {'id': 'e0', 'text': '先核对原始发票，再确认审批人。'},
      ];
      final result = await buildCreatorMethods(
        evidence,
        (_, input) async {
          if (input is List) {
            return '''
[
  {
    "problem": "核对报销凭证",
    "applies_when": "收到报销单时",
    "limits": "不涉及跨期账",
    "steps": [
      {"action": "先核对原始发票", "evidence_ids": ["e0"]}
    ]
  }
]
''';
          }
          return '{"supported":[0]}';
        },
      );
      expect(result, hasLength(1));
      expect(result.single['problem'], '核对报销凭证');
    });

    test('automatically splits failing batch in half and recovers methods',
        () async {
      final evidence = <Map<String, Object>>[
        {'id': 'e0', 'text': '方法一：先看现金流再看估值。'},
        {'id': 'e1', 'text': '方法二：先做最小原型验证需求。'},
      ];
      final batchSizes = <int>[];
      final result = await buildCreatorMethods(
        evidence,
        (_, input) async {
          if (input is List) {
            batchSizes.add(input.length);
            if (input.length > 1) {
              // Simulate truncated JSON when the batch has multiple entries.
              return '{"methods":[{"problem":"截断的';
            }
            final cue = input.single as Map;
            final id = cue['id'] as String;
            return jsonEncode({
              'methods': [
                {
                  'problem': id == 'e0' ? '看现金流与估值' : '最小原型验证',
                  'applies_when': '评估阶段',
                  'limits': '需真实数据',
                  'steps': [
                    {'action': '按证据执行', 'evidence_ids': [id]}
                  ],
                }
              ]
            });
          }
          return '{"supported":[0]}';
        },
      );
      expect(batchSizes, [2, 2, 2, 1, 1]);
      expect(
        result.map((m) => m['problem']),
        unorderedEquals(['看现金流与估值', '最小原型验证']),
      );
    });

    test('distills strictly per work_id and reports current/total work count',
        () async {
      final evidence = <Map<String, Object>>[
        {'id': 'w1:1:cue:0', 'work_id': 'w1', 'text': '作品一第一句：先算现金流。'},
        {'id': 'w1:1:cue:1', 'work_id': 'w1', 'text': '作品一第二句：再看毛利率。'},
        {'id': 'w2:1:cue:0', 'work_id': 'w2', 'text': '作品二：先做最小原型验证。'},
        {'id': 'w3:1:cue:0', 'work_id': 'w3', 'text': '作品三：复盘用户留存率。'},
      ];
      final seenWorks = <List<Object?>>[];
      final progress = <(int, int)>[];
      final result = await buildCreatorMethods(
        evidence,
        (_, input) async {
          if (input is List) {
            seenWorks.add(
              input.map((e) => (e as Map)['work_id']).toList(),
            );
            final firstId = (input.first as Map)['id'] as String;
            final workId = (input.first as Map)['work_id'] as String;
            return jsonEncode({
              'methods': [
                {
                  'problem': '方法-$workId',
                  'applies_when': '通用场景',
                  'limits': '需结合数据',
                  'steps': [
                    {
                      'action': '执行-$workId',
                      'evidence_ids': [firstId],
                    },
                  ],
                },
              ],
            });
          }
          return '{"supported":[0]}';
        },
        onBatch: (current, total) => progress.add((current, total)),
      );
      expect(seenWorks, [
        ['w1', 'w1'],
        ['w2'],
        ['w3'],
      ]);
      expect(progress, [(1, 3), (2, 3), (3, 3)]);
      expect(result.map((m) => m['problem']), ['方法-w1', '方法-w2', '方法-w3']);
    });

    test('buildCreatorMethods reports sub-step stages including review and retry',
        () async {
      final evidence = [
        {'id': 'e1', 'work_id': 'w1', 'title': '作品1', 'text': '核心方法步骤'},
      ];
      final stages = <String>[];
      var extractCalls = 0;
      final result = await buildCreatorMethods(
        evidence,
        (_, input) async {
          if (input is List) {
            extractCalls++;
            if (extractCalls == 1) return 'not json';
            return jsonEncode({
              'methods': [
                {
                  'problem': '核心方法',
                  'applies_when': '通用场景',
                  'limits': '无',
                  'steps': [
                    {
                      'action': '执行步骤',
                      'evidence_ids': ['e1'],
                    },
                  ],
                },
              ],
            });
          }
          return '{"supported":[0]}';
        },
        onStage: stages.add,
        concurrency: 1,
      );
      expect(result, hasLength(1));
      expect(stages, [
        '正在蒸馏第 1/1 个作品：提炼核心方法…',
        '正在蒸馏第 1/1 个作品：重试提炼（第 2/3 次）…',
        '正在蒸馏第 1/1 个作品：核对 1 条候选方法…',
      ]);
    });

    test('buildCreatorMethods runs worker pool concurrently and reports completed count',
        () async {
      final evidence = [
        for (var i = 1; i <= 10; i++)
          {'id': 'e$i', 'work_id': 'w$i', 'title': '作品$i', 'text': '核心方法$i'},
      ];
      final stages = <String>[];
      var inFlight = 0;
      var maxInFlight = 0;
      final checkpoints = <List<int>>[];

      final result = await buildCreatorMethods(
        evidence,
        (_, input) async {
          if (input is List) {
            inFlight++;
            if (inFlight > maxInFlight) maxInFlight = inFlight;
            await Future<void>.delayed(const Duration(milliseconds: 15));
            inFlight--;
            final entry = input.first as Map<String, Object>;
            final id = entry['id'] as String;
            return jsonEncode({
              'methods': [
                {
                  'problem': '方法-$id',
                  'applies_when': '通用场景',
                  'limits': '无',
                  'steps': [
                    {
                      'action': '执行-$id',
                      'evidence_ids': [id],
                    },
                  ],
                },
              ],
            });
          }
          return '{"supported":[0]}';
        },
        concurrency: 6,
        onStage: stages.add,
        onCheckpointProgress: (_, __, ___, completedGroups) async {
          checkpoints.add(List<int>.from(completedGroups));
        },
      );

      expect(result, hasLength(10));
      expect(maxInFlight, greaterThan(1));
      expect(maxInFlight, lessThanOrEqualTo(6));
      expect(stages.first, '正在蒸馏：已完成 0/10 个');
      expect(stages.last, '正在蒸馏：已完成 10/10 个');
      expect(checkpoints.last, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);
    });

    test('buildCreatorMethods resumes from non-contiguous completedGroups',
        () async {
      final evidence = [
        for (var i = 1; i <= 4; i++)
          {'id': 'e$i', 'work_id': 'w$i', 'title': '作品$i', 'text': '核心方法$i'},
      ];
      final processedIds = <String>[];
      final stages = <String>[];

      final result = await buildCreatorMethods(
        evidence,
        (_, input) async {
          if (input is List) {
            final id = (input.first as Map<String, Object>)['id'] as String;
            processedIds.add(id);
            return jsonEncode({
              'methods': [
                {
                  'problem': '方法-$id',
                  'applies_when': '通用场景',
                  'limits': '无',
                  'steps': [
                    {
                      'action': '执行-$id',
                      'evidence_ids': [id],
                    },
                  ],
                },
              ],
            });
          }
          return '{"supported":[0]}';
        },
        completedGroups: const {0, 2},
        acceptedMethods: [
          {
            'id': 'existing-0',
            'problem': '方法-e1',
            'applies_when': '通用场景',
            'limits': '无',
            'steps': [
              {
                'action': '执行-e1',
                'evidence_ids': ['e1'],
              },
            ],
          },
          {
            'id': 'existing-2',
            'problem': '方法-e3',
            'applies_when': '通用场景',
            'limits': '无',
            'steps': [
              {
                'action': '执行-e3',
                'evidence_ids': ['e3'],
              },
            ],
          },
        ],
        onStage: stages.add,
      );

      expect(processedIds.toSet(), {'e2', 'e4'});
      expect(result, hasLength(4));
      expect(stages.first, '正在蒸馏：已完成 2/4 个');
      expect(stages.last, '正在蒸馏：已完成 4/4 个');
    });

    test('buildCreatorMethods aborts remaining queue on fatal worker error',
        () async {
      final evidence = [
        for (var i = 1; i <= 12; i++)
          {'id': 'e$i', 'work_id': 'w$i', 'title': '作品$i', 'text': '核心方法$i'},
      ];
      final started = <String>[];

      await expectLater(
        buildCreatorMethods(
          evidence,
          (_, input) async {
            if (input is List) {
              final id = (input.first as Map<String, Object>)['id'] as String;
              started.add(id);
              if (id == 'e1') {
                throw StateError('api key invalid');
              }
              await Future<void>.delayed(const Duration(milliseconds: 20));
              return '{"methods":[]}';
            }
            return '{"supported":[]}';
          },
          concurrency: 3,
        ),
        throwsA(isA<StateError>()),
      );

      // Only the initial batch of workers (up to concurrency=3) should have started.
      expect(started.length, lessThanOrEqualTo(3));
    });

    test('extractStreamingPointsPreview incrementally decodes partial JSON text',
        () {
      expect(extractStreamingPointsPreview('{"points":[{"te'), '');
      expect(
        extractStreamingPointsPreview(
          r'{"points":[{"text":"第一条建议\n分点',
        ),
        '第一条建议\n分点',
      );
      expect(
        extractStreamingPointsPreview(
          r'{"points":[{"text":"第一条\"重点\"","evidence_ids":["e1"]},{"text":"第二条',
        ),
        '第一条"重点"\n\n第二条',
      );
    });

    test('answerCreatorRoundtable emits streaming deltas before finalizing citations',
        () async {
      final expert = <String, Object?>{
        'id': 'c1',
        'name': '测试博主',
        'version': 1,
        'evidence': jsonEncode([
          {'id': 'e1', 'text': '先做小步验证再放大投入'},
        ]),
        'content': jsonEncode({'methods': const []}),
      };
      final started = <String>[];
      final deltas = <String>[];
      final done = <Map<String, Object>>[];

      final replies = await answerCreatorRoundtable(
        question: '怎么验证想法',
        experts: [expert],
        complete: (_, __) async => throw StateError('should use stream'),
        completeStream: (_, __) async* {
          yield '{"points":[{"text":"先做';
          yield '小步验证","evidence_ids":["e1"]}]}';
        },
        onReplyStart: (meta) => started.add(meta['name'] as String),
        onReplyDelta: (_, preview) => deltas.add(preview),
        onReplyDone: done.add,
      );

      expect(started, ['测试博主']);
      expect(deltas, ['先做', '先做小步验证']);
      expect(done, hasLength(1));
      expect(replies.single['text'], '先做小步验证 [1]');
    });

    test('answerCreatorRoundtable streams multiple experts in parallel before summary',
        () async {
      final expertA = <String, Object?>{
        'id': 'c1',
        'name': '博主A',
        'version': 1,
        'evidence': jsonEncode([
          {'id': 'e1', 'text': 'A的证据内容'},
        ]),
        'content': jsonEncode({'methods': const []}),
      };
      final expertB = <String, Object?>{
        'id': 'c2',
        'name': '博主B',
        'version': 1,
        'evidence': jsonEncode([
          {'id': 'e2', 'text': 'B的证据内容'},
        ]),
        'content': jsonEncode({'methods': const []}),
      };
      var inFlight = 0;
      var maxInFlight = 0;
      final started = <String>[];

      final replies = await answerCreatorRoundtable(
        question: '两位怎么看',
        experts: [expertA, expertB],
        complete: (_, __) async => throw StateError('should use stream'),
        completeStream: (_, data) async* {
          final map = data as Map<String, Object?>;
          if (map.containsKey('answers')) {
            yield '{"points":[{"text":"综合两位观点","evidence_ids":["e1","e2"]}]}';
            return;
          }
          inFlight++;
          if (inFlight > maxInFlight) maxInFlight = inFlight;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          inFlight--;
          final evidence = map['evidence'] as List;
          final id = (evidence.first as Map)['id'] as String;
          yield '{"points":[{"text":"回答-$id","evidence_ids":["$id"]}]}';
        },
        onReplyStart: (meta) => started.add(meta['name'] as String),
      );

      expect(maxInFlight, 2);
      expect(started, ['博主A', '博主B', '系统综合']);
      expect(replies.map((r) => (r['expert'] as Map)['name']).toList(), [
        '博主A',
        '博主B',
        '系统综合',
      ]);
    });

    test('appendCreatorSyncLogEntry isolates portrait lane from main pipeline',
        () {
      final logs = <CreatorSyncLogEntry>[];
      appendCreatorSyncLogEntry(
        logs,
        time: '14:24:58',
        tag: '蒸馏',
        text: '正在蒸馏第 1/1 个作品：提炼核心方法…',
        state: CreatorSyncLogState.active,
      );
      appendCreatorSyncLogEntry(
        logs,
        time: '14:25:08',
        tag: '形象',
        text: '圆桌形象已生成，已安排第 7 席。',
        state: CreatorSyncLogState.done,
      );
      expect(logs[0].state, CreatorSyncLogState.active);
      expect(logs[1].state, CreatorSyncLogState.done);

      appendCreatorSyncLogEntry(
        logs,
        time: '14:26:10',
        tag: '蒸馏',
        text: '正在蒸馏第 1/1 个作品：核对 1 条候选方法…',
        state: CreatorSyncLogState.active,
      );
      expect(logs[0].state, CreatorSyncLogState.done);
      expect(logs[1].state, CreatorSyncLogState.done);
      expect(logs[2].state, CreatorSyncLogState.active);
    });
  });
}
