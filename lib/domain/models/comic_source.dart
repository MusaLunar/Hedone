/// Supported comic data sources in Hedone.
enum ComicSource {
  jmcomic,
  bika,
  ehentai;

  String get displayName => switch (this) {
    ComicSource.jmcomic => 'JMComic',
    ComicSource.bika => '哔咔',
    ComicSource.ehentai => 'E-Hentai',
  };

  String get shortLabel => switch (this) {
    ComicSource.jmcomic => 'JM',
    ComicSource.bika => 'Bika',
    ComicSource.ehentai => 'EH',
  };

  static ComicSource fromString(String? value) {
    return ComicSource.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ComicSource.jmcomic,
    );
  }
}

/// Source scope used in Explore and Search views.
enum SourceScope {
  all,
  jmcomic,
  bika,
  ehentai;

  String get label => switch (this) {
    SourceScope.all => '多源聚合',
    SourceScope.jmcomic => 'JMComic',
    SourceScope.bika => 'Bika',
    SourceScope.ehentai => 'E-Hentai',
  };
}
