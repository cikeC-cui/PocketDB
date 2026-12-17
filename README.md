# <img src="android/app/src/main/res/drawable-nodpi/frog.png" width="46" alt=""> PocketDB

在 Android 手机上直连 MySQL、MariaDB 和 PostgreSQL，查表、看字段、运行只读查询。支持内网与 VPN，无需单独部署服务。

<p>
  <img src="docs/home.png" width="23%" alt="我的连接">
  <img src="docs/connect.png" width="23%" alt="新建连接">
  <img src="docs/tables.png" width="23%" alt="数据目录">
  <img src="docs/editor.png" width="23%" alt="SQL 编辑器">
</p>

<p>
  <img src="docs/light.png" width="23%" alt="暖白主题">
  <img src="docs/rows.png" width="23%" alt="浏览数据">
  <img src="docs/fields.png" width="23%" alt="字段结构">
  <img src="docs/detail.png" width="23%" alt="行详情">
</p>

截图由 Flutter 组件测试使用示例数据渲染。系统字体、状态栏和键盘随设备而异。

## 安装

支持 Android 7.0（API 24）及以上。登录 GitHub，打开 [Android 构建记录](https://github.com/cikeC-cui/PocketDB/actions/workflows/android.yml)，选择最近成功的 main 分支构建，在 Artifacts 下载 `PocketDB-android`，解压后安装 `PocketDB.apk`。压缩包内附 SHA-256 校验值，构建产物保留 30 天。

开发预览版使用构建机的调试签名。不同构建之间签名可能变化，无法直接覆盖安装。卸载会清除本机连接记录。正式分发前请自行配置并保管签名密钥。

## 我的连接

首页列出本机已保存的连接，支持按名称、主机、账号、库名和数据库类型搜索。首次安装为空列表。点右上角齿轮可以切换「跟随系统」「暖白」或「墨绿」，新安装默认采用墨绿。

- 点「新建连接」填写信息。名称可选，留空就显示库名。「测试连接」验证访问权限，不会新增记录。「保存并连接」成功后进入数据目录。
- 第一条新连接预选为默认，之后可以通过三点菜单更改。首页置顶默认连接，其余按最近使用排序。没有设置默认时，首页突出显示最近使用的一条。
- 点「浏览表」或「SQL 查询」打开相应功能。已保存密码的连接可以直接使用，未保存密码时会打开配置页供补填。程序启动时不会自动访问服务器。
- 「已连接」表示本次打开应用后成功验证过且未断开的会话。数据库操作使用短连接，不会一直占用服务器连接。点目录左上角返回首页可保留本次会话。点断开图标或三点菜单中的「断开连接」结束会话。
- 三点菜单也支持编辑和移除。移除需要确认，只操作本机记录。旧版记录在保留应用数据升级时可以继续使用，保存条数不再限于最近 10 条。

## 表与查询

在数据目录选择「全部」「表」或「视图」，搜索会同步更新各项计数。主键以金色钥匙标记。点进一行后，可以在当前页内切换上、下一行，或复制某个字段的值。复制内容将进入系统剪贴板，请留意敏感数据。

SQL 编辑器会高亮关键字、字符串和数字。轻点编辑区下方的常用子句，即可在光标处插入 SQL，或替换选中的片段。

## 记住连接与密码

- 「记住密码」默认关闭。开启后，首次成功保存时在本机加密存储。编辑表单只显示保存状态，不回填密码明文。改名或切换默认连接不影响密码索引。
- 关闭「记住密码」会立即清除当前记录的已存密码。移除连接也会删除对应密码。未选择记住密码时，仍可在本次会话内使用已验证的连接。
- 修改主机、端口、用户名、数据库类型或 TLS 设置会停用当前密码的自动复用。在同一服务器与账号下切换库可以继续使用本次凭据。

## 选择数据库

填写主机、端口、账号和密码后，点「数据库名」旁的下拉箭头即可搜索库名。也可留空库名，直接点「保存并连接」后选择。已连接时，点目录页上方的双向箭头切换库。切换成功后会清空表名筛选。如果目标库已有独立连接，将转到该连接；否则会更新当前记录的库名。

- MySQL 和 MariaDB 允许不指定库。初始库显示「未指定」时，请从当前账号可见的列表选择，不会自动选中第一个库。
- PostgreSQL 需要先连接到一个库。库名留空时，应用先尝试与用户名同名的库。如果此库不存在或拒绝连接权限，再尝试 `postgres`。两者都不可用时，手动填入有权限的库名。列表仅显示允许连接且当前账号具有 CONNECT 权限的非模板库。

## 连接与查询

1. 手机连上可信内网或 VPN，确认数据库允许该网络访问。请使用只授予所需表查询权限的独立账号。
2. 选择数据库类型，填写主机 IP 或域名、端口、用户名和密码。数据库名可以留空。MySQL 和 MariaDB 默认使用 3306，PostgreSQL 默认使用 5432。
3. 点「保存并连接」。搜索表名或模式，选择表或视图。点「字段」查看类型、可空性和主键。数据页可横向滑动，点一行展开并长按选取文本。
4. 点「编辑 SQL」带入当前表的查询，或在数据目录点「SQL 查询」。返回编辑器时会保留本次输入。可先试运行以下语句。

```sql
SELECT 42 AS answer
```

## 连接与数据边界

- 默认启用 TLS 并验证证书和主机名。请使用与证书匹配的域名和设备信任的证书链。不会自动降级。关闭 TLS 会失去传输保护，部分 MySQL 账号仍要求安全认证。
- 每次操作单独建立数据库连接。连接名称、默认标记、连接类型、主机、端口、库名、用户名和 TLS 选项保存在应用私有偏好设置中。密码只在用户勾选后交给 [flutter_secure_storage](https://pub.dev/packages/flutter_secure_storage) 在 Android 设备上加密保存，不会写入普通偏好设置的连接记录。能够解锁设备并打开应用的人可以使用已保存的连接。请避免在共享设备上记住密码。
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

在本地环境中设置 `DB_ENGINE`（`mysql`、`maria` 或 `postgres`）、`DB_HOST`、`DB_NAME`、`DB_USER` 和 `DB_PASSWORD`。可选 `DB_PORT`、`DB_SCHEMA` 和 `DB_TLS`。仅在隔离的本地测试网络中按需将 `DB_TLS` 设为 `off`。运行 `dart run tool/smoke.dart` 验证空库名发现、当前库、表目录、主键、分页、中文、空值和空结果。PostgreSQL 测试账号还需能连接同名库或 `postgres`。请勿把真实连接信息写入仓库或公开日志。

## 许可

项目源码使用 [MIT 许可](LICENSE)。数据库图标由 [Simple Icons](https://pub.dev/packages/simple_icons) 提供。各品牌商标归其权利人所有。第三方依赖遵循各自的许可协议。
