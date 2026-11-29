import 'dart:math' as math;

import '../../core/app_dependencies.dart';
import '../../data/ehentai/eh_url.dart';
import '../../domain/models/comic_item.dart';
import '../../domain/models/comic_source.dart';

/// Confidence classification for a cross-source comic match.
enum CrossSourceConfidence {
  high('高度疑似同本'),
  medium('可能相关'),
  low('模糊匹配');

  const CrossSourceConfidence(this.label);
  final String label;
}

/// Generated search query candidate shown as selectable chips.
class CrossSourceCandidateQuery {
  const CrossSourceCandidateQuery({
    required this.query,
    required this.label,
  });

  final String query;
  final String label;
}

/// Ranked cross-source search match with explanation tags.
class CrossSourceMatch {
  const CrossSourceMatch({
    required this.comic,
    required this.score,
    required this.confidence,
    required this.matchedReasons,
  });

  final ComicSummary comic;
  final double score;
  final CrossSourceConfidence confidence;
  final List<String> matchedReasons;

  int get percent => (score * 100).round().clamp(0, 100);
}

/// Pure title normalization, candidate query generation, and multi-signal
/// cross-source similarity scoring for JMComic / Bika / E-Hentai.
class CrossSourceMatcher {
  static final RegExp _bracketedPattern = RegExp(
    r'(\[[^\]]*\]|\([^\)]*\)|【[^】]*】|（[^）]*）|\{[^\}]*\}|［[^］]*］|〔[^〕]*〕)',
  );

  static final RegExp _noiseTokenPattern = RegExp(
    r'\b(?:c\d{2,3}|comic1(?:☆\d+)?|comitia\d*|dl版|dl|digital|decensored|uncensored|'
    r'chinese|english|japanese|korean|r18|ongoing|complete|web)\b|'
    r'(?:中国翻訳|中国翻译|中文版?|漢化|汉化|机翻|機翻|个人汉化|個人漢化|嵌字|扫图|掃圖|'
    r'無修正|无修正|無修|无修|步兵|去码|去碼|デジタル|単行本|单行本|高画质|高畫質|'
    r'コミケ\d*|例大祭\d*)',
    caseSensitive: false,
  );

  static final RegExp _edgePunctuationPattern = RegExp(
    r'^[\s\-_~|/:·•—!?.,]+|[\s\-_~|/:·•—!?.,]+$',
  );

  static final RegExp _comparisonStripPattern = RegExp(
    r'[\s\p{P}\p{S}]',
    unicode: true,
  );

  /// Converts full-width ASCII (`FF01..FF5E`) and ideographic spaces (`3000`) to half-width.
  static String toHalfWidth(String input) {
    if (input.isEmpty) return '';
    final sb = StringBuffer();
    for (final unit in input.runes) {
      if (unit == 0x3000) {
        sb.writeCharCode(0x20);
      } else if (unit >= 0xFF01 && unit <= 0xFF5E) {
        sb.writeCharCode(unit - 0xFEE0);
      } else {
        sb.writeCharCode(unit);
      }
    }
    return sb.toString();
  }

  /// Strips bracketed group/event/translation modifiers and normalizes whitespace.
  static String normalizeTitle(String raw) {
    var working = toHalfWidth(raw).trim();
    if (working.isEmpty) return '';

    final withoutBrackets = working
        .replaceAll(_bracketedPattern, ' ')
        .replaceAll(_noiseTokenPattern, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(_edgePunctuationPattern, '')
        .trim();

    if (withoutBrackets.isNotEmpty) {
      return withoutBrackets;
    }

    // If the entire title was inside brackets (e.g., `[Core Title]`), keep inner words.
    final unwrapped = working
        .replaceAll(RegExp(r'[\[\]\(\)【】（）\{\}［］〔〕]'), ' ')
        .replaceAll(_noiseTokenPattern, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(_edgePunctuationPattern, '')
        .trim();
    return unwrapped.isNotEmpty ? unwrapped : working;
  }

  /// Compact lowercased comparison key removing spaces and punctuation.
  static String comparisonKey(String raw) {
    final cleaned = normalizeTitle(raw).toLowerCase();
    return cleaned.replaceAll(_comparisonStripPattern, '');
  }

  /// Extracts normalized author / circle / artist names from summary, detail tags, and brackets.
  static List<String> extractCreators(
    ComicSummary summary, {
    ComicDetail? detail,
  }) {
    final rawCandidates = <String>[];

    void addSplit(String value) {
      final hw = toHalfWidth(value).trim();
      if (hw.isEmpty) return;
      // Extract nested parenthetical author e.g. `Circle (Author)` -> Circle & Author
      final parenMatch = RegExp(r'^(.+?)\(([^)]+)\)$').firstMatch(hw);
      if (parenMatch != null) {
        rawCandidates.add(parenMatch.group(1)!.trim());
        rawCandidates.add(parenMatch.group(2)!.trim());
      }
      for (final part in hw.split(RegExp(r'[,、/&|]+'))) {
        final clean = part.trim();
        if (clean.isNotEmpty) rawCandidates.add(clean);
      }
    }

    addSplit(summary.author);
    if (detail != null) {
      for (final key in const ['artist', 'group', '作者', '社团', '社團', 'circle']) {
        final list = detail.tagGroups[key];
        if (list != null) {
          for (final item in list) {
            addSplit(item);
          }
        }
      }
    }

    for (final text in [summary.title, if (detail != null) detail.titleJpn]) {
      final hw = toHalfWidth(text);
      for (final match in RegExp(r'[\[【]([^\]】]{1,40})[\]】]').allMatches(hw)) {
        final inside = match.group(1)?.trim() ?? '';
        if (inside.isEmpty) continue;
        final strippedNoise = inside
            .replaceAll(_noiseTokenPattern, '')
            .replaceAll(_edgePunctuationPattern, '')
            .trim();
        if (strippedNoise.length >= 2) {
          addSplit(strippedNoise);
        }
      }
    }

    final seen = <String>{};
    final result = <String>[];
    for (final c in rawCandidates) {
      final stripped = c
          .replaceAll(_noiseTokenPattern, '')
          .replaceAll(_edgePunctuationPattern, '')
          .trim();
      if (stripped.length < 2) continue;
      final key = stripped.toLowerCase();
      if (seen.add(key)) {
        result.add(stripped);
      }
    }
    return result;
  }

  /// Builds prioritized candidate search queries from source comic metadata.
  static List<CrossSourceCandidateQuery> buildCandidateQueries(
    ComicSummary summary, {
    ComicDetail? detail,
  }) {
    final result = <CrossSourceCandidateQuery>[];
    final seenLower = <String>{};

    void addCandidate(String query, String label) {
      final q = query.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (q.isEmpty) return;
      if (seenLower.add(q.toLowerCase())) {
        result.add(CrossSourceCandidateQuery(query: q, label: label));
      }
    }

    final cleanPrimary = normalizeTitle(summary.title);
    final cleanJpn = detail != null ? normalizeTitle(detail.titleJpn) : '';
    final creators = extractCreators(summary, detail: detail);
    final primaryCreator = creators.isNotEmpty ? creators.first : '';

    if (cleanPrimary.isNotEmpty) {
      addCandidate(cleanPrimary, '主标题');
    }
    if (cleanJpn.isNotEmpty &&
        comparisonKey(cleanJpn) != comparisonKey(cleanPrimary)) {
      addCandidate(cleanJpn, '日文原名');
    }
    if (cleanPrimary.isNotEmpty &&
        primaryCreator.isNotEmpty &&
        !cleanPrimary.toLowerCase().contains(primaryCreator.toLowerCase())) {
      addCandidate('$cleanPrimary $primaryCreator', '标题+作者');
    }
    if (cleanJpn.isNotEmpty &&
        primaryCreator.isNotEmpty &&
        comparisonKey(cleanJpn) != comparisonKey(cleanPrimary) &&
        !cleanJpn.toLowerCase().contains(primaryCreator.toLowerCase())) {
      addCandidate('$cleanJpn $primaryCreator', '原名+作者');
    }
    if (primaryCreator.isNotEmpty) {
      addCandidate(primaryCreator, '作者/社团');
    }
    final rawTitle = summary.title.trim();
    if (rawTitle.isNotEmpty) {
      addCandidate(rawTitle, '原始标题');
    }

    return result;
  }

  /// Computes normalized similarity `[0.0, 1.0]` between two comic titles.
  static double computeTitleSimilarity(String a, String b) {
    final ka = comparisonKey(a);
    final kb = comparisonKey(b);
    if (ka.isEmpty || kb.isEmpty) return 0.0;
    if (ka == kb) return 1.0;

    final minLen = math.min(ka.length, kb.length);
    final maxLen = math.max(ka.length, kb.length);
    if (minLen >= 3 && (ka.contains(kb) || kb.contains(ka))) {
      return (0.78 + 0.20 * (minLen / maxLen)).clamp(0.0, 0.99);
    }

    final dice = _bigramDice(ka, kb);
    final lcs = _lcsRatio(ka, kb);
    return (0.6 * dice + 0.4 * lcs).clamp(0.0, 1.0);
  }

  static double _bigramDice(String a, String b) {
    final aRunes = a.runes.toList();
    final bRunes = b.runes.toList();
    if (aRunes.length < 2 || bRunes.length < 2) {
      final aSet = aRunes.toSet();
      final bSet = bRunes.toSet();
      final inter = aSet.intersection(bSet).length;
      return (2.0 * inter) / (aSet.length + bSet.length);
    }

    Map<int, int> buildBigrams(List<int> runes) {
      final counts = <int, int>{};
      for (var i = 0; i < runes.length - 1; i++) {
        final key = (runes[i] << 21) ^ runes[i + 1];
        counts[key] = (counts[key] ?? 0) + 1;
      }
      return counts;
    }

    final mapA = buildBigrams(aRunes);
    final mapB = buildBigrams(bRunes);
    var intersection = 0;
    mapA.forEach((k, countA) {
      final countB = mapB[k];
      if (countB != null) {
        intersection += math.min(countA, countB);
      }
    });
    final total = (aRunes.length - 1) + (bRunes.length - 1);
    return total == 0 ? 0.0 : (2.0 * intersection) / total;
  }

  static double _lcsRatio(String a, String b) {
    final ra = a.runes.toList();
    final rb = b.runes.toList();
    if (ra.isEmpty || rb.isEmpty) return 0.0;
    // Cap length to keep DP quadratic bound instant even on pathological titles.
    final la = ra.length > 96 ? ra.sublist(0, 96) : ra;
    final lb = rb.length > 96 ? rb.sublist(0, 96) : rb;

    var prev = List<int>.filled(lb.length + 1, 0);
    var curr = List<int>.filled(lb.length + 1, 0);
    for (var i = 1; i <= la.length; i++) {
      for (var j = 1; j <= lb.length; j++) {
        if (la[i - 1] == lb[j - 1]) {
          curr[j] = prev[j - 1] + 1;
        } else {
          curr[j] = math.max(prev[j], curr[j - 1]);
        }
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
      curr.fillRange(0, curr.length, 0);
    }
    return prev[lb.length] / math.max(la.length, lb.length);
  }

  /// Scores a target [candidate] comic against [source] (and optional [sourceDetail]).
  static CrossSourceMatch scoreCandidate({
    required ComicSummary source,
    ComicDetail? sourceDetail,
    required ComicSummary candidate,
  }) {
    final sourceTitles = <String>[
      source.title,
      if (sourceDetail != null && sourceDetail.titleJpn.isNotEmpty)
        sourceDetail.titleJpn,
    ];
    final candidateTitles = <String>[
      candidate.title,
      if (candidate.subtitle.isNotEmpty) candidate.subtitle,
    ];

    var titleScore = 0.0;
    for (final st in sourceTitles) {
      for (final ct in candidateTitles) {
        final s = computeTitleSimilarity(st, ct);
        if (s > titleScore) titleScore = s;
      }
    }

    final reasons = <String>[];
    if (titleScore >= 0.80) {
      reasons.add('标题高度吻合');
    } else if (titleScore >= 0.45) {
      reasons.add('标题相似');
    }

    final sourceCreators = extractCreators(source, detail: sourceDetail)
        .map((c) => c.toLowerCase())
        .toList();
    final candidateHaystack = [
      candidate.author,
      candidate.subtitle,
      candidate.title,
      ...candidate.tags,
    ].map((e) => toHalfWidth(e).toLowerCase()).join(' ');

    var creatorMatched = false;
    for (final creator in sourceCreators) {
      if (creator.length >= 2 && candidateHaystack.contains(creator)) {
        creatorMatched = true;
        break;
      }
    }
    final creatorBonus = creatorMatched ? 0.20 : 0.0;
    if (creatorMatched) {
      reasons.add('作者/社团一致');
    }

    var pageBonus = 0.0;
    final sp = source.pageCount ?? 0;
    final cp = candidate.pageCount ?? 0;
    if (sp > 0 && cp > 0) {
      final diff = (sp - cp).abs();
      final ratio = math.min(sp, cp) / math.max(sp, cp);
      if (diff <= 2 || ratio >= 0.92) {
        pageBonus = 0.10;
        reasons.add('页数高度接近');
      } else if (diff <= 6 || ratio >= 0.80) {
        pageBonus = 0.05;
        reasons.add('页数接近');
      }
    }

    var total = (titleScore * 0.78 + creatorBonus + pageBonus).clamp(0.0, 1.0);
    if (titleScore >= 0.95 && total < 0.90) {
      total = 0.90;
    }

    final confidence = total >= 0.72
        ? CrossSourceConfidence.high
        : (total >= 0.42
              ? CrossSourceConfidence.medium
              : CrossSourceConfidence.low);

    if (reasons.isEmpty) {
      reasons.add('关键词命中');
    }

    return CrossSourceMatch(
      comic: candidate,
      score: total,
      confidence: confidence,
      matchedReasons: reasons,
    );
  }

  /// Target comic sources ordered `JMComic → Bika → E-Hentai`, excluding [current].
  static List<ComicSource> targetSourcesFor(ComicSource current) {
    return [
      ComicSource.jmcomic,
      ComicSource.bika,
      ComicSource.ehentai,
    ].where((s) => s != current).toList();
  }

  /// Executes a cross-source search against one target source and returns sorted matches.
  static Future<List<CrossSourceMatch>> searchSource({
    required AppDependencies deps,
    required ComicSource target,
    required String query,
    required ComicSummary source,
    ComicDetail? sourceDetail,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final ComicListResult res;
    switch (target) {
      case ComicSource.jmcomic:
        res = await deps.jmRepo.search(query: trimmed, sort: 'mv', page: 1);
      case ComicSource.bika:
        res = await deps.bikaRepo.advancedSearch(
          keyword: trimmed,
          sort: 'dd',
          page: 1,
        );
      case ComicSource.ehentai:
        res = await deps.ehRepo.fetchGalleryList(
          searchQuery: trimmed,
          enabledCategoryMask: EhUrl.allCategoryMask,
        );
    }

    final matches = res.items
        .where((item) => item.uniqueKey != source.uniqueKey)
        .map(
          (item) => scoreCandidate(
            source: source,
            sourceDetail: sourceDetail,
            candidate: item,
          ),
        )
        .toList()
      ..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        return (b.comic.rating ?? 0).compareTo(a.comic.rating ?? 0);
      });

    return matches;
  }
}
