# <img src="android/app/src/main/res/drawable-nodpi/frog.png" width="46" alt=""> PocketDB

在 Android 手机上直连 MySQL、MariaDB 和 PostgreSQL，查表、看字段、运行只读查询。支持内网与 VPN，无需单独部署服务。

<p>
  <img src="docs/connect.png" width="23%" alt="连接数据库">
  <img src="docs/tables.png" width="23%" alt="查找表和视图">
  <img src="docs/rows.png" width="23%" alt="浏览表数据">
  <img src="docs/editor.png" width="23%" alt="编辑 SQL">
</p>

<p>
  <img src="docs/night.png" width="23%" alt="墨绿主题">
  <img src="docs/fields.png" width="23%" alt="字段结构">
  <img src="docs/detail.png" width="23%" alt="查看单行">
  <img src="docs/dark-result.png" width="23%" alt="墨绿主题查询结果">
</p>

截图由 Flutter 组件测试使用示例数据渲染。系统字体、状态栏和键盘随设备而异。

## 安装

支持 Android 7.0（API 24）及以上。登录 GitHub，打开 [Android 构建记录](https://github.com/cikeC-cui/PocketDB/actions/workflows/android.yml)，选择最近成功的 main 分支构建，在 Artifacts 下载 `PocketDB-android`，解压后安装 `PocketDB.apk`。压缩包内附 SHA-256 校验值，构建产物保留 30 天。

开发预览版使用构建机的调试签名。不同构建之间签名可能变化，无法直接覆盖安装。卸载会清除本机连接记录。正式分发前请自行配置并保管签名密钥。

## 外观与操作

连接页右侧的日月图标可以切换「跟随系统」「暖白」和「墨绿」，选择会保存在本机。点「最近连接」可以重新载入已保存的配置。

在数据目录选择「全部」「表」或「视图」，搜索会同步更新各项计数。主键以金色钥匙标记。点进一行后，可以在当前页内切换上、下一行，或复制某个字段的值。复制内容将进入系统剪贴板，请留意敏感数据。

SQL 编辑器会高亮关键字、字符串和数字。轻点编辑区下方的常用子句，即可在光标处插入 SQL，或替换选中的片段。

## 连接与查询

1. 手机连上可信内网或 VPN，确认数据库允许该网络访问。请使用只授予所需表查询权限的独立账号。
2. 选择数据库类型，填写主机 IP 或域名、端口、数据库名、用户名和密码。MySQL 和 MariaDB 默认使用 3306，PostgreSQL 默认使用 5432。
3. 点「连接并查看表」。搜索表名或模式，选择表或视图。点「字段」查看类型、可空性和主键。数据页可横向滑动，点一行展开并长按选取文本。
4. 点「编辑 SQL」带入当前表的查询，或在数据目录点「SQL 查询」。返回编辑器时会保留本次输入。可先试运行以下语句。

```sql
SELECT 42 AS answer
```

## 连接与数据边界

- 默认启用 TLS 并验证证书和主机名。请使用与证书匹配的域名和设备信任的证书链。不会自动降级。关闭 TLS 会失去传输保护，部分 MySQL 账号仍要求安全认证。
- 每次操作单独建立数据库连接。密码保留在当前会话内，应用不主动写入磁盘。勾选「记住连接信息」后，最近 10 项连接的类型、主机、端口、库名、用户名和 TLS 选项保存在应用私有偏好设置中，可在「最近连接」内用记录旁的 × 移除。
- 仅接受可用作子查询的单条 `SELECT`。不支持注释、额外分号、井号、反斜杠或写入语句。联表查询若有重复列名，请使用别名。语法限制和只读事务用于降低误操作风险，函数等仍可能产生副作用。权限控制依赖服务器上的账号授权。参见 [MySQL 事务文档](https://dev.mysql.com/doc/refman/8.4/en/commit.html) 和 [PostgreSQL 只读事务说明](https://www.postgresql.org/docs/current/sql-set-transaction.html)。
- 每页显示 50 行，多取 1 行判断是否还有下一页。浏览表时优先按主键排序。没有主键或需要稳定翻页时，请用唯一字段显式排序。翻页会重新查询，期间数据可能变化。大文本或二进制字段较多时，建议只选择需要的列。
- 连接超时设为 8 秒，查询超时设为 20 秒。客户端超时后，服务器可能仍在处理查询。应用不提供数据库写入、SSH 隧道或自定义 CA 导入功能。

## 本地构建

使用 Flutter 3.41.9、JDK 17、Android SDK 36 和对应的 Android 构建工具。在项目根目录运行以下命令。

```sh
flutter pub get --enforce-lockfile
flutter analyze
flutter test
flutter build apk --release
```

输出文件为 `build/app/outputs/flutter-apk/app-release.apk`。构建依赖版本见 [pubspec.lock](pubspec.lock)。数据库驱动使用 [mysql_dart](https://pub.dev/packages/mysql_dart) 和 [postgres](https://pub.dev/packages/postgres)。

## 可选的真库验证

在独立测试库预先创建 `pocket_sample` 表，按顺序包含 `id INTEGER PRIMARY KEY`、`city VARCHAR(80)`、`note VARCHAR(80)`。准备 52 行，id 从 1 到 52，第 52 行的 city 为「上海」，note 为 SQL NULL。脚本只读取测试数据。

在本地环境中设置 `DB_ENGINE`（`mysql`、`maria` 或 `postgres`）、`DB_HOST`、`DB_NAME`、`DB_USER` 和 `DB_PASSWORD`。可选 `DB_PORT`、`DB_SCHEMA` 和 `DB_TLS`。仅在隔离的本地测试网络中按需将 `DB_TLS` 设为 `off`。运行 `dart run tool/smoke.dart` 验证表目录、主键、分页、中文、空值和空结果。请勿把真实连接信息写入仓库或公开日志。

## 许可

项目源码使用 [MIT 许可](LICENSE)。第三方依赖遵循各自的许可协议。
