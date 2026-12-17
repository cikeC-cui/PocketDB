import 'dart:convert';

enum Engine {
  mysql('MySQL', 3306),
  maria('MariaDB', 3306),
  postgres('PostgreSQL', 5432);

  const Engine(this.title, this.port);
  final String title;
  final int port;
}

class Profile {
  const Profile({
    required this.engine,
    required this.host,
    required this.port,
    required this.database,
    required this.user,
    required this.tls,
  });

  final Engine engine;
  final String host;
  final int port;
  final String database;
  final String user;
  final bool tls;

  bool get isPostgres => engine == Engine.postgres;
  String get address => '$host:$port';

  Profile atDatabase(String name) => Profile(
    engine: engine,
    host: host,
    port: port,
    database: name,
    user: user,
    tls: tls,
  );

  bool sameServer(Profile other) =>
      engine == other.engine &&
      host == other.host &&
      port == other.port &&
      user == other.user &&
      tls == other.tls;

  String encode() => jsonEncode({
    'engine': engine.name,
    'host': host,
    'port': port,
    'database': database,
    'user': user,
    'tls': tls,
  });

  static Profile? decode(String entry) {
    try {
      if (jsonDecode(entry) case {
        'engine': String kind,
        'host': String host,
        'port': int port,
        'database': String database,
        'user': String user,
        'tls': bool tls,
      }) {
        return Profile(
          engine: Engine.values.byName(kind),
          host: host,
          port: port,
          database: database,
          user: user,
          tls: tls,
        );
      }
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
    return null;
  }
}
