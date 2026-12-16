package com.vyse.player.exoplayer

import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.TrackGroup
import androidx.media3.common.Tracks

internal data class PendingTrackRestore(
  val audio: TrackRestoreIdentity?,
  val subtitle: TrackRestoreIdentity?,
  val subtitleDisabled: Boolean
)

internal data class TrackRestoreIdentity(
  val type: Int,
  val groupIndex: Int,
  val trackIndex: Int,
  val formatId: String?,
  val label: String?,
  val language: String?,
  val sampleMimeType: String?,
  val codecs: String?,
  val channelCount: Int,
  val sampleRate: Int,
  val selectionFlags: Int
)

internal data class TrackRestoreMatch(
  val group: Tracks.Group,
  val trackGroup: TrackGroup,
  val trackIndex: Int,
  val format: Format,
  val score: Int
)

internal fun captureSelectedTrackIdentity(tracks: Tracks, type: Int): TrackRestoreIdentity? {
  var typeGroupIndex = 0
  for (group in tracks.groups) {
    if (group.type != type) continue
    val trackIndex = selectedTrackIndex(group)
    if (trackIndex != null) {
      return buildTrackRestoreIdentity(type, typeGroupIndex, trackIndex, group.mediaTrackGroup.getFormat(trackIndex))
    }
    typeGroupIndex++
  }
  return null
}

internal fun captureMappedTrackIdentity(
  trackId: String?,
  trackMap: Map<String, TrackGroup>,
  type: Int
): TrackRestoreIdentity? {
  if (trackId == null || trackId == "no") return null
  val trackGroup = trackMap[trackId] ?: return null
  if (trackGroup.length == 0) return null
  val groupIndex = trackId.substringAfter('_', "").toIntOrNull() ?: -1
  return buildTrackRestoreIdentity(type, groupIndex, 0, trackGroup.getFormat(0))
}

private fun selectedTrackIndex(group: Tracks.Group): Int? {
  if (!group.isSelected) return null
  for (trackIndex in 0 until group.mediaTrackGroup.length) {
    if (group.isTrackSelected(trackIndex)) return trackIndex
  }
  return if (group.mediaTrackGroup.length > 0) 0 else null
}

private fun buildTrackRestoreIdentity(
  type: Int,
  groupIndex: Int,
  trackIndex: Int,
  format: Format
): TrackRestoreIdentity = TrackRestoreIdentity(
  type = type,
  groupIndex = groupIndex,
  trackIndex = trackIndex,
  formatId = normalizedText(format.id),
  label = normalizedText(format.label),
  language = normalizedLanguage(format.language),
  sampleMimeType = normalizedText(format.sampleMimeType),
  codecs = normalizedText(format.codecs),
  channelCount = format.channelCount,
  sampleRate = format.sampleRate,
  selectionFlags = format.selectionFlags
)

internal fun hasSelectedTextTrack(tracks: Tracks): Boolean = tracks.groups.any { it.type == C.TRACK_TYPE_TEXT && it.isSelected }

internal fun shouldWaitForRestoreTracks(pending: PendingTrackRestore, tracks: Tracks): Boolean {
  val hasAudioGroups = tracks.groups.any { it.type == C.TRACK_TYPE_AUDIO }
  val hasTextGroups = tracks.groups.any { it.type == C.TRACK_TYPE_TEXT }
  return (pending.audio != null && !hasAudioGroups) ||
    (pending.subtitle != null && !hasTextGroups)
}

internal fun findTrackRestoreMatch(tracks: Tracks, identity: TrackRestoreIdentity): TrackRestoreMatch? {
  var bestMatch: TrackRestoreMatch? = null
  var typeGroupIndex = 0
  for (group in tracks.groups) {
    if (group.type != identity.type) continue
    val trackGroup = group.mediaTrackGroup
    for (trackIndex in 0 until trackGroup.length) {
      val format = trackGroup.getFormat(trackIndex)
      val score = scoreTrackRestoreMatch(identity, format, typeGroupIndex, trackIndex)
      if (bestMatch == null || score > bestMatch.score) {
        bestMatch = TrackRestoreMatch(group, trackGroup, trackIndex, format, score)
      }
    }
    typeGroupIndex++
  }

  val minimumScore = if (identity.type == C.TRACK_TYPE_AUDIO) 35 else 30
  return bestMatch?.takeIf { it.score >= minimumScore }
}

private fun scoreTrackRestoreMatch(
  identity: TrackRestoreIdentity,
  format: Format,
  groupIndex: Int,
  trackIndex: Int
): Int {
  var score = 0
  val candidateId = normalizedText(format.id)
  if (identity.formatId != null && candidateId != null) {
    score += if (identity.formatId == candidateId) 100 else -15
  }
  val candidateLabel = normalizedText(format.label)
  if (identity.label != null && candidateLabel != null && identity.label == candidateLabel) score += 40
  val candidateLanguage = normalizedLanguage(format.language)
  if (identity.language != null && candidateLanguage != null && identity.language == candidateLanguage) score += 30
  val candidateMime = normalizedText(format.sampleMimeType)
  if (identity.sampleMimeType != null && candidateMime != null && identity.sampleMimeType == candidateMime) score += 12
  val candidateCodecs = normalizedText(format.codecs)
  if (identity.codecs != null && candidateCodecs != null && identity.codecs == candidateCodecs) score += 8
  if (identity.channelCount != Format.NO_VALUE && identity.channelCount == format.channelCount) score += 6
  if (identity.sampleRate != Format.NO_VALUE && identity.sampleRate == format.sampleRate) score += 4
  if (identity.selectionFlags == format.selectionFlags) score += 3
  if (identity.groupIndex == groupIndex) score += 20
  if (identity.trackIndex == trackIndex) score += 5
  return score
}

internal fun TrackRestoreMatch.isSelected(): Boolean = group.isSelected && group.isTrackSelected(trackIndex)

internal fun TrackRestoreIdentity.describe(): String {
  val parts = mutableListOf<String>()
  language?.let { parts.add("lang=$it") }
  label?.let { parts.add("label=$it") }
  sampleMimeType?.let { parts.add("mime=$it") }
  codecs?.let { parts.add("codecs=$it") }
  if (channelCount != Format.NO_VALUE) parts.add("channels=$channelCount")
  if (sampleRate != Format.NO_VALUE) parts.add("rate=$sampleRate")
  formatId?.let { parts.add("id=$it") }
  parts.add("group=$groupIndex")
  return parts.joinToString(",")
}

internal fun Format.describeTrackFormat(): String {
  val parts = mutableListOf<String>()
  normalizedLanguage(language)?.let { parts.add("lang=$it") }
  normalizedText(label)?.let { parts.add("label=$it") }
  normalizedText(sampleMimeType)?.let { parts.add("mime=$it") }
  normalizedText(codecs)?.let { parts.add("codecs=$it") }
  if (channelCount != Format.NO_VALUE) parts.add("channels=$channelCount")
  if (sampleRate != Format.NO_VALUE) parts.add("rate=$sampleRate")
  normalizedText(id)?.let { parts.add("id=$it") }
  return parts.joinToString(",")
}

private fun normalizedText(value: String?): String? = value?.trim()?.takeIf { it.isNotEmpty() }

private fun normalizedLanguage(value: String?): String? = normalizedText(value)?.lowercase()?.takeUnless { it == "und" }
