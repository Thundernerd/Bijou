import 'dart:convert';
import 'dart:math' as math;

import 'lan_sync_models.dart';

typedef LanLedger = Map<String, Map<String, Map<String, LanLedgerEntry>>>;
typedef LanDeviceCursors = Map<String, Map<String, Map<String, Map<String, Object?>>>>;

class LanLedgerEntry {
  const LanLedgerEntry({
    required this.hash,
    required this.updatedMs,
    required this.lamport,
    required this.deviceId,
    required this.deleted,
  });

  final int hash;
  final int updatedMs;
  final int lamport;
  final String deviceId;
  final bool deleted;

  Map<String, Object?> toJson() => {'h': hash, 'u': updatedMs, 'l': lamport, 'dev': deviceId, if (deleted) 'del': true};

  static LanLedgerEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    return LanLedgerEntry(
      hash: (raw['h'] as num?)?.toInt() ?? 0,
      updatedMs: (raw['u'] as num?)?.toInt() ?? 0,
      lamport: (raw['l'] as num?)?.toInt() ?? 0,
      deviceId: '${raw['dev'] ?? ''}',
      deleted: raw['del'] == true,
    );
  }
}

void decodeLanLedgerInto(LanLedger target, String raw, {required int tombstoneCutoffMs}) {
  final decoded = json.decode(raw) as Map<String, dynamic>;
  for (final prof in decoded.entries) {
    final byKind = <String, Map<String, LanLedgerEntry>>{};
    if (prof.value is Map) {
      for (final kind in (prof.value as Map).entries) {
        final byKey = <String, LanLedgerEntry>{};
        if (kind.value is Map) {
          for (final item in (kind.value as Map).entries) {
            final entry = LanLedgerEntry.fromJson(item.value);
            if (entry == null) continue;
            if (entry.deleted && entry.updatedMs > 0 && entry.updatedMs < tombstoneCutoffMs) continue;
            byKey['${item.key}'] = entry;
          }
        }
        if (byKey.isNotEmpty) byKind['${kind.key}'] = byKey;
      }
    }
    if (byKind.isNotEmpty) target[prof.key] = byKind;
  }
}

String encodeLanLedger(LanLedger ledger) => json.encode({
  for (final prof in ledger.entries)
    prof.key: {
      for (final kind in prof.value.entries) kind.key: {for (final e in kind.value.entries) e.key: e.value.toJson()},
    },
});

void decodeLanCursorsInto(LanDeviceCursors target, String raw) {
  final decoded = json.decode(raw) as Map<String, dynamic>;
  for (final prof in decoded.entries) {
    final byMedia = <String, Map<String, Map<String, Object?>>>{};
    if (prof.value is Map) {
      for (final media in (prof.value as Map).entries) {
        final byDev = <String, Map<String, Object?>>{};
        if (media.value is Map) {
          for (final dev in (media.value as Map).entries) {
            if (dev.value is Map) {
              byDev['${dev.key}'] = Map<String, Object?>.from(dev.value as Map);
            }
          }
        }
        if (byDev.isNotEmpty) byMedia['${media.key}'] = byDev;
      }
    }
    if (byMedia.isNotEmpty) target[prof.key] = byMedia;
  }
}

bool lanRemoteWinsCausal(LanSyncRecord r, int normalizedRemoteMs, LanLedgerEntry local) {
  if (r.lamport != local.lamport) return r.lamport > local.lamport;
  if (normalizedRemoteMs != local.updatedMs) return normalizedRemoteMs > local.updatedMs;
  return r.deviceId.compareTo(local.deviceId) > 0;
}

bool mergeLanRecord({
  required LanSyncRecord r,
  required int normalizedRemoteMs,
  required LanLedgerEntry? localMeta,
  required Map<String, dynamic>? localData,
  required Map<String, dynamic> Function(Map<String, dynamic> mine, Map<String, dynamic> theirs)? mergeFn,
  required String selfDeviceId,
  required void Function(Map<String, dynamic>? nextData, LanLedgerEntry nextMeta) onApply,
  required void Function(LanSyncRecord counter) onCounterDiff,
}) {
  if (r.deleted) {
    if (localData == null && localMeta?.deleted == true) {
      return false;
    }
    if (localMeta == null || lanRemoteWinsCausal(r, normalizedRemoteMs, localMeta)) {
      onApply(
        null,
        LanLedgerEntry(
          hash: 0,
          updatedMs: normalizedRemoteMs,
          lamport: math.max(r.lamport, (localMeta?.lamport ?? 0) + 1),
          deviceId: r.deviceId,
          deleted: true,
        ),
      );
      return true;
    }
    if (localData != null) {
      onCounterDiff(
        LanSyncRecord(
          profileId: r.profileId,
          kind: r.kind,
          key: r.key,
          data: localData,
          updatedMs: localMeta.updatedMs,
          lamport: localMeta.lamport,
          deviceId: localMeta.deviceId,
          deleted: false,
          hash: localMeta.hash,
        ),
      );
    }
    return false;
  }

  if (localData == null) {
    if (localMeta != null && localMeta.deleted && !lanRemoteWinsCausal(r, normalizedRemoteMs, localMeta)) {
      // Local deletion tombstone beats stale incoming item: notify sender to delete too.
      onCounterDiff(
        LanSyncRecord(
          profileId: r.profileId,
          kind: r.kind,
          key: r.key,
          data: const {},
          updatedMs: localMeta.updatedMs,
          lamport: localMeta.lamport,
          deviceId: localMeta.deviceId,
          deleted: true,
          hash: 0,
        ),
      );
      return false;
    }
    onApply(
      r.data,
      LanLedgerEntry(
        hash: LanSyncCrypto.canonicalHash(r.data),
        updatedMs: normalizedRemoteMs,
        lamport: r.lamport,
        deviceId: r.deviceId,
        deleted: false,
      ),
    );
    return true;
  }

  final localHash = LanSyncCrypto.canonicalHash(localData);
  if (localHash == r.hash) return false;

  if (mergeFn != null) {
    final merged = mergeFn(localData, r.data);
    final mergedHash = LanSyncCrypto.canonicalHash(merged);
    final mergedLamport = math.max(localMeta?.lamport ?? 0, r.lamport) + (mergedHash != r.hash ? 1 : 0);
    final mergedMs = math.max(localMeta?.updatedMs ?? 0, normalizedRemoteMs);
    if (mergedHash != localHash) {
      onApply(
        merged,
        LanLedgerEntry(
          hash: mergedHash,
          updatedMs: mergedMs,
          lamport: mergedLamport,
          deviceId: selfDeviceId,
          deleted: false,
        ),
      );
    }
    if (mergedHash != r.hash) {
      onCounterDiff(
        LanSyncRecord(
          profileId: r.profileId,
          kind: r.kind,
          key: r.key,
          data: merged,
          updatedMs: mergedMs,
          lamport: mergedLamport,
          deviceId: selfDeviceId,
          deleted: false,
          hash: mergedHash,
        ),
      );
    }
    return mergedHash != localHash;
  }

  if (localMeta == null || lanRemoteWinsCausal(r, normalizedRemoteMs, localMeta)) {
    onApply(
      r.data,
      LanLedgerEntry(
        hash: LanSyncCrypto.canonicalHash(r.data),
        updatedMs: normalizedRemoteMs,
        lamport: r.lamport,
        deviceId: r.deviceId,
        deleted: false,
      ),
    );
    return true;
  }

  onCounterDiff(
    LanSyncRecord(
      profileId: r.profileId,
      kind: r.kind,
      key: r.key,
      data: localData,
      updatedMs: localMeta.updatedMs,
      lamport: localMeta.lamport,
      deviceId: localMeta.deviceId,
      deleted: false,
      hash: localHash,
    ),
  );
  return false;
}
