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
    this.alias = '',
    this.pinned = false,
  });

  final Engine engine;
  final String host;
  final int port;
  final String database;
  final String user;
  final bool tls;
  final String alias;
  final bool pinned;
  String get title => alias.isEmpty ? database : alias;

  bool get isPostgres => engine == Engine.postgres;
  String get address => '$host:$port';

  Profile atDatabase(String name) => copy(database: name);

  Profile copy({String? database, String? alias, bool? pinned}) => Profile(
    engine: engine,
    host: host,
    port: port,
    database: database ?? this.database,
    alias: alias ?? this.alias,
    pinned: pinned ?? this.pinned,
    user: user,
    tls: tls,
  );

  bool sameServer(Profile other) =>
      engine == other.engine &&
      host == other.host &&
      port == other.port &&
      user == other.user &&
      tls == other.tls;

  // Keep the v0.3 credential identifier independent of presentation metadata.
  String get identity => jsonEncode(_endpoint);
  Map<String, Object> get _endpoint => {
    'engine': engine.name,
    'host': host,
    'port': port,
    'database': database,
    'user': user,
    'tls': tls,
  };

  String encode() => jsonEncode({
    ..._endpoint,
    if (alias.isNotEmpty) 'alias': alias,
    if (pinned) 'pinned': true,
  });

  static Profile? decode(String entry) {
    try {
      final data = jsonDecode(entry);
      if (data case {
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
          pinned: data['pinned'] == true,
          alias: data['alias'] is String ? data['alias'] as String : '',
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
