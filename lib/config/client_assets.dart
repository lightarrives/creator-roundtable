class ClientAssets {
  ClientAssets._();

  static String? packageName;

  static String path(String asset) =>
      packageName == null ? asset : 'packages/$packageName/$asset';
}
