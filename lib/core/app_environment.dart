class AppEnvironment {
  const AppEnvironment._();

  static const name = String.fromEnvironment('APP_ENV', defaultValue: 'prod');
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://music.rengarjs.cn/api',
  );
}
