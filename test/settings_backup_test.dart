import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/account/account_sync.dart' show SyncSource;
import 'package:vyse_tv/data/account/settings_backup.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/tmdb_key.dart';
import 'package:vyse_tv/data/lan_sync/lan_bubble_sync.dart';
import 'package:vyse_tv/data/lan_sync/lan_sync_models.dart';
import 'package:vyse_tv/screens/profile/backup_settings.dart';

class _TestHttpOverrides extends HttpOverrides {}

class _MemStore {
  final settings = <String, Map<String, dynamic>>{'themeId': {'v': 'vyse'}, 'autoNext': {'v': true}};
  final mylist = <String, Map<String, dynamic>>{};
  final rev = ValueNotifier(0);

  List<SyncSource> sources() => [
    SyncSource(
      kind: 'settings',
      remoteWinsFirst: true,
      snapshot: () async => {for (final e in settings.entries) e.key: Map<String, dynamic>.from(e.value)},
      apply: (k, d) async {
        if (d == null) {
          settings.remove(k);
        } else {
          settings[k] = Map<String, dynamic>.from(d);
        }
        rev.value++;
      },
      changes: rev,
    ),
    SyncSource(
      kind: 'mylist',
      snapshot: () async => {for (final e in mylist.entries) e.key: Map<String, dynamic>.from(e.value)},
      apply: (k, d) async {
        if (d == null) {
          mylist.remove(k);
        } else {
          mylist[k] = Map<String, dynamic>.from(d);
        }
        rev.value++;
      },
      changes: rev,
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VyseBackupService & VyseBackupDocument', () {
    late Directory tempDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await AppSettings.initialize();
      tempDir = await Directory.systemTemp.createTemp('bijou_backup_test_');
      VyseBackupService.instance.useFolder(tempDir);
    });

    tearDown(() async {
      VyseBackupService.instance.useFolder(null);
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('exports selected scopes, preserves credentials privacy by default, and roundtrips merge vs replace', () async {
      final storeA = _MemStore();
      storeA.mylist['movie_1'] = {'title': 'Dune'};
      AppSettings.displayName.set('Alex');

      final prefsA = await SharedPreferences.getInstance();
      final nodeA = LanBubbleNode(
        prefs: prefsA,
        enableUdp: false,
        bindAddress: InternetAddress.loopbackIPv4,
        initialIdentity: const LanDeviceIdentity(deviceId: 'devA', deviceName: 'Living Room PC', platform: 'windows'),
      );
      await nodeA.initialize(storeA.sources(), overridePort: 0);
      await nodeA.setCategoryEnabled(LanSyncCategories.video, false);
      await nodeA.addManualPeer('192.168.1.55:47832');

      try {
        final noCredsDoc = await VyseBackupService.instance.exportDocument(
          scopes: VyseBackupScopes.fullNoCredentialsPreset,
          sources: storeA.sources(),
          lanNode: nodeA,
        );
        expect(noCredsDoc.containsCredentials, isFalse);
        final parsed = VyseBackupDocument.parseJsonOrThrow(noCredsDoc.encode());
        final p = parsed.preview();
        expect(p.containsCredentials, isFalse);
        expect(p.availableScopes, containsAll(['settings', 'video', 'lan_prefs', 'profile_identity']));
        expect(p.scopeCounts['video'], 1);

        await TmdbKey.restoreKeyFromBackup('0123456789abcdef0123456789abcdef');
        addTearDown(TmdbKey.remove);
        final withCredsDoc = await VyseBackupService.instance.exportDocument(
          scopes: VyseBackupScopes.completeWithCredentialsPreset,
          sources: storeA.sources(),
          lanNode: nodeA,
        );
        expect(withCredsDoc.containsCredentials, isTrue);

        SharedPreferences.setMockInitialValues({});
        await AppSettings.initialize();
        AppSettings.displayName.set('Guest TV');

        final storeB = _MemStore();
        storeB.mylist['movie_local_only'] = {'title': 'Local Movie'};
        final prefsB = await SharedPreferences.getInstance();
        final nodeB = LanBubbleNode(
          prefs: prefsB,
          enableUdp: false,
          bindAddress: InternetAddress.loopbackIPv4,
          initialIdentity: const LanDeviceIdentity(deviceId: 'devB', deviceName: 'Bedroom TV', platform: 'android'),
        );
        await nodeB.initialize(storeB.sources(), overridePort: 0);
        try {
          final mergeRes = await VyseBackupService.instance.applyDocument(
            VyseBackupDocument.parseJsonOrThrow(withCredsDoc.encode()),
            scopes: VyseBackupScopes.completeWithCredentialsPreset,
            replaceExisting: false,
            createSafetySnapshot: true,
            sources: storeB.sources(),
            lanNode: nodeB,
          );
          expect(mergeRes.safetyBackupPath, isNotNull);
          expect(File(mergeRes.safetyBackupPath!).existsSync(), isTrue);
          expect(storeB.mylist.keys, containsAll(['movie_1', 'movie_local_only']));
          expect(AppSettings.displayName.value, 'Alex');
          expect(nodeB.config.value.disabledCategories, contains(LanSyncCategories.video));
          expect(nodeB.config.value.manualPeers, contains('192.168.1.55:47832'));
          expect(nodeB.identity.value.deviceId, 'devB');

          final replaceRes = await VyseBackupService.instance.applyDocument(
            parsed,
            scopes: {LanSyncCategories.video, LanSyncCategories.settings},
            replaceExisting: true,
            createSafetySnapshot: false,
            sources: storeB.sources(),
            lanNode: nodeB,
          );
          expect(replaceRes.removedItems, 1);
          expect(storeB.mylist.containsKey('movie_local_only'), isFalse);
          expect(storeB.mylist.containsKey('movie_1'), isTrue);
          expect(storeB.settings['themeId']?['v'], 'vyse');
        } finally {
          await nodeB.dispose();
        }
      } finally {
        await nodeA.dispose();
      }
    });

    test('saves, lists, and deletes local backup files & transfers over BackupWebBridge HTTP', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final store = _MemStore()..mylist['m1'] = {'title': 'Blade Runner'};
        final prefs = await SharedPreferences.getInstance();
        final node = LanBubbleNode(
          prefs: prefs,
          enableUdp: false,
          bindAddress: InternetAddress.loopbackIPv4,
          initialIdentity: const LanDeviceIdentity(deviceId: 'devW', deviceName: 'Bridge Host', platform: 'windows'),
        );
        await node.initialize(store.sources(), overridePort: 0);

        final doc = await VyseBackupService.instance.exportDocument(
          scopes: VyseBackupScopes.fullNoCredentialsPreset,
          sources: store.sources(),
          lanNode: node,
        );
        final saved = await VyseBackupService.instance.saveToFile(doc);
        var files = await VyseBackupService.instance.listLocalBackups();
        expect(files.length, 1);
        expect(files.first.file.path, saved.path);
        expect(files.first.fileName, startsWith('bijou-backup-'));
        expect(files.first.isSafetySnapshot, isFalse);

        VyseBackupDocument? receivedUpload;
        final bridge = BackupWebBridge(
          buildDocument: () => doc,
          onUploaded: (d) async {
            receivedUpload = d;
          },
        );
        final session = await bridge.start(bindAddress: InternetAddress.loopbackIPv4, overrideHost: '127.0.0.1');

        final client = HttpClient();
        try {
          final badReq = await client.getUrl(Uri.parse('http://127.0.0.1:${session.port}/download?t=wrong'));
          final badRes = await badReq.close();
          expect(badRes.statusCode, HttpStatus.forbidden);
          await badRes.drain<void>();

          final dlReq = await client.getUrl(Uri.parse('http://127.0.0.1:${session.port}/download?t=${session.token}'));
          final dlRes = await dlReq.close();
          expect(dlRes.statusCode, HttpStatus.ok);
          expect(dlRes.headers.value('content-disposition'), matches(RegExp(r'filename="bijou-backup-[0-9-]+\.json"')));
          final body = await utf8.decodeStream(dlRes);
          final downloadedDoc = VyseBackupDocument.parseJsonOrThrow(body);
          expect(downloadedDoc.categories['video']?['mylist']?.containsKey('m1'), isTrue);

          final upReq = await client.postUrl(Uri.parse('http://127.0.0.1:${session.port}/upload?t=${session.token}'));
          upReq.headers.contentType = ContentType.json;
          upReq.write(doc.encode());
          final upRes = await upReq.close();
          expect(upRes.statusCode, HttpStatus.ok);
          await upRes.drain<void>();
          expect(receivedUpload, isNotNull);
          expect(receivedUpload!.deviceName, 'Bridge Host');
        } finally {
          client.close(force: true);
          await bridge.stop();
          await VyseBackupService.instance.deleteBackupFile(saved);
          files = await VyseBackupService.instance.listLocalBackups();
          expect(files, isEmpty);
          await node.dispose();
        }
      }, _TestHttpOverrides());
    });

    test('writes bijou- names; old vysetv- files still list, restore, and count as snapshots', () async {
      final store = _MemStore()..mylist['m_old'] = {'title': 'Alien'};
      final prefs = await SharedPreferences.getInstance();
      final node = LanBubbleNode(
        prefs: prefs,
        enableUdp: false,
        bindAddress: InternetAddress.loopbackIPv4,
        initialIdentity: const LanDeviceIdentity(deviceId: 'devN', deviceName: 'Name Host', platform: 'windows'),
      );
      await node.initialize(store.sources(), overridePort: 0);
      try {
        final doc = await VyseBackupService.instance.exportDocument(
          scopes: VyseBackupScopes.fullNoCredentialsPreset,
          sources: store.sources(),
          lanNode: node,
        );

        final snapshot = await VyseBackupService.instance.saveToFile(doc, safetySnapshot: true);
        expect(snapshot.uri.pathSegments.last, startsWith('bijou-pre-import-'));

        final sep = Platform.pathSeparator;
        final oldBackup = File('${tempDir.path}${sep}vysetv-backup-20250101-120000.json');
        await oldBackup.writeAsString(doc.encode(pretty: true));
        final oldSnapshot = File('${tempDir.path}${sep}vysetv-pre-import-20250101-120500.json');
        await oldSnapshot.writeAsString(doc.encode(pretty: true));

        final files = await VyseBackupService.instance.listLocalBackups();
        final byName = {for (final f in files) f.fileName: f};
        expect(byName.keys, containsAll([snapshot.uri.pathSegments.last, 'vysetv-backup-20250101-120000.json', 'vysetv-pre-import-20250101-120500.json']));
        expect(byName[snapshot.uri.pathSegments.last]!.isSafetySnapshot, isTrue);
        expect(byName['vysetv-pre-import-20250101-120500.json']!.isSafetySnapshot, isTrue);
        expect(byName['vysetv-backup-20250101-120000.json']!.isSafetySnapshot, isFalse);

        // The old backup still restores.
        final restoreInto = _MemStore();
        final read = await VyseBackupService.instance.readBackupFile(byName['vysetv-backup-20250101-120000.json']!.file);
        await VyseBackupService.instance.applyDocument(
          read,
          scopes: VyseBackupScopes.fullNoCredentialsPreset,
          replaceExisting: false,
          createSafetySnapshot: false,
          sources: restoreInto.sources(),
          lanNode: node,
        );
        expect(restoreInto.mylist.keys, contains('m_old'));
      } finally {
        await node.dispose();
      }
    });

    testWidgets('BackupSettingsView renders cleanly on Phone & TV and saves + restores backups via preview dialog', (t) async {
      final store = _MemStore()..mylist['m42'] = {'title': 'Spirited Away'};
      final prefs = await SharedPreferences.getInstance();
      final node = LanBubbleNode(
        prefs: prefs,
        enableUdp: false,
        bindAddress: InternetAddress.loopbackIPv4,
        initialIdentity: const LanDeviceIdentity(deviceId: 'devUI', deviceName: 'UI Phone', platform: 'android'),
      );
      await node.initialize(store.sources(), overridePort: 0);

      final errors = <FlutterErrorDetails>[];
      final prev = FlutterError.onError;
      FlutterError.onError = errors.add;
      try {
        for (final size in const [Size(390, 844), Size(960, 540)]) {
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1.0;
          await t.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: BackupSettingsView(
                    service: VyseBackupService.instance,
                    lanNode: node,
                    sources: store.sources(),
                  ),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
          await t.pumpAndSettle();
          expect(find.text('Export backup'), findsOneWidget);
          expect(find.text('Import & Restore'), findsOneWidget);
          expect(find.text('Save Backup'), findsOneWidget);
        }

        await t.ensureVisible(find.text('Save Backup'));
        await t.pumpAndSettle();
        await t.tap(find.text('Save Backup'));
        for (var i = 0; i < 30 && find.text('Restore...').evaluate().isEmpty; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
          await t.pump();
        }
        await t.pumpAndSettle();
        expect(find.text('Restore...'), findsOneWidget);

        store.mylist.clear();
        await t.ensureVisible(find.text('Restore...'));
        await t.pumpAndSettle();
        await t.tap(find.text('Restore...'));
        for (var i = 0; i < 30 && find.text('Review backup before restoring').evaluate().isEmpty; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
          await t.pump();
        }
        await t.pumpAndSettle();
        expect(find.text('Review backup before restoring'), findsOneWidget);

        await t.tap(find.textContaining('Restore ('));
        for (var i = 0; i < 30 && !store.mylist.containsKey('m42'); i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
          await t.pump();
        }
        await t.pumpAndSettle();
        expect(store.mylist.containsKey('m42'), isTrue);

        await t.pumpWidget(const SizedBox.shrink());
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        expect(errors, isEmpty);
      } finally {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        FlutterError.onError = prev;
        await t.runAsync(node.dispose);
      }
    });
  });
}
