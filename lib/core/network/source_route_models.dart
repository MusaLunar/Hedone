/// Unified route node model and latency ranking helpers shared by
/// JMComic API / Image CDN route selection and E-Hentai acceleration node selection.
enum RouteLatencyTone {
  probing,
  ok,
  warning,
  error,
}

class RouteNodeOption {
  const RouteNodeOption({
    required this.id,
    required this.title,
    required this.subtitle,
    this.latencyMs,
    this.isSelected = false,
    this.isProbing = false,
    this.errorMessage,
    this.badgeNote,
    this.extra,
  });

  final String id;
  final String title;
  final String subtitle;
  final int? latencyMs;
  final bool isSelected;
  final bool isProbing;
  final String? errorMessage;
  final String? badgeNote;
  final Object? extra;

  bool get isReachable => latencyMs != null;

  RouteLatencyTone get latencyTone =>
      classifyRouteLatency(latencyMs, isProbing: isProbing);
}

RouteLatencyTone classifyRouteLatency(
  int? latencyMs, {
  bool isProbing = false,
}) {
  if (isProbing) return RouteLatencyTone.probing;
  if (latencyMs == null) return RouteLatencyTone.error;
  if (latencyMs <= 450) return RouteLatencyTone.ok;
  if (latencyMs <= 1100) return RouteLatencyTone.warning;
  return RouteLatencyTone.error;
}

List<RouteNodeOption> sortRouteNodes(Iterable<RouteNodeOption> nodes) {
  final list = List<RouteNodeOption>.from(nodes);
  list.sort((a, b) {
    final aMs = a.latencyMs ?? (a.isProbing ? 1 << 28 : 1 << 29);
    final bMs = b.latencyMs ?? (b.isProbing ? 1 << 28 : 1 << 29);
    if (aMs != bMs) return aMs.compareTo(bMs);
    if (a.isSelected != b.isSelected) return a.isSelected ? -1 : 1;
    return a.title.compareTo(b.title);
  });
  return list;
}

RouteNodeOption? pickFastestRouteNode(Iterable<RouteNodeOption> nodes) {
  RouteNodeOption? best;
  for (final node in nodes) {
    final ms = node.latencyMs;
    if (ms == null) continue;
    if (best == null || ms < best.latencyMs!) {
      best = node;
    }
  }
  return best;
}
