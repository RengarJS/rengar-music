class AppEnvironment {
  const AppEnvironment._();

  static const name = String.fromEnvironment('APP_ENV', defaultValue: 'prod');
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://rengar-music-api.rengarjs.cn',
  );
}
