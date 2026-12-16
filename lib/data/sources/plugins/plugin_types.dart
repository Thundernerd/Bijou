bool isReadingType(Object? type) => const {
  'comic', 'manga', 'novel', 'lightnovel', 'light_novel',
}.contains('$type'.trim().toLowerCase());
