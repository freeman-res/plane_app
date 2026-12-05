class NoteSpan {
  const NoteSpan({
    required this.text,
    this.fontFamily = 'sans',
    this.fontSize = 14,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.color,
    this.highlight,
    this.strike = false,
    this.doubleUnderline = false,
    this.superscript = false,
    this.subscript = false,
    this.smallCaps = false,
    this.allCaps = false,
    this.hidden = false,
  });

  final String text;
  final String fontFamily;
  final int fontSize;
  final bool bold, italic, underline, strike, doubleUnderline;
  final bool superscript, subscript, smallCaps, allCaps, hidden;
  final String? color;
  final String? highlight;

  factory NoteSpan.fromJson(Map<String, dynamic> json) => NoteSpan(
    text: json['text'] as String,
    fontFamily: json['font_family'] as String? ?? 'sans',
    fontSize: json['font_size'] as int? ?? 14,
    bold: json['bold'] as bool? ?? false,
    italic: json['italic'] as bool? ?? false,
    underline: json['underline'] as bool? ?? false,
    color: json['color'] as String?,
    highlight: json['highlight'] as String?,
    strike: json['strike'] as bool? ?? false,
    doubleUnderline: json['double_underline'] as bool? ?? false,
    superscript: json['superscript'] as bool? ?? false,
    subscript: json['subscript'] as bool? ?? false,
    smallCaps: json['small_caps'] as bool? ?? false,
    allCaps: json['all_caps'] as bool? ?? false,
    hidden: json['hidden'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'text': text,
    'font_family': fontFamily,
    'font_size': fontSize,
    'bold': bold,
    'italic': italic,
    'underline': underline,
    'color': color,
    'highlight': highlight,
    'strike': strike,
    'double_underline': doubleUnderline,
    'superscript': superscript,
    'subscript': subscript,
    'small_caps': smallCaps,
    'all_caps': allCaps,
    'hidden': hidden,
  };

  NoteSpan copyWith({
    String? text,
    String? fontFamily,
    int? fontSize,
    bool? bold,
    bool? italic,
    bool? underline,
    String? color,
    bool clearColor = false,
    String? highlight,
    bool clearHighlight = false,
    bool? strike,
    bool? doubleUnderline,
    bool? superscript,
    bool? subscript,
    bool? smallCaps,
    bool? allCaps,
    bool? hidden,
  }) => NoteSpan(
    text: text ?? this.text,
    fontFamily: fontFamily ?? this.fontFamily,
    fontSize: fontSize ?? this.fontSize,
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    underline: underline ?? this.underline,
    color: clearColor ? null : color ?? this.color,
    highlight: clearHighlight ? null : highlight ?? this.highlight,
    strike: strike ?? this.strike,
    doubleUnderline: doubleUnderline ?? this.doubleUnderline,
    superscript: superscript ?? this.superscript,
    subscript: subscript ?? this.subscript,
    smallCaps: smallCaps ?? this.smallCaps,
    allCaps: allCaps ?? this.allCaps,
    hidden: hidden ?? this.hidden,
  );
}

class NoteBlock {
  const NoteBlock({
    this.type = 'paragraph',
    this.spans = const [],
    this.alignment = 'left',
    this.lineSpacing = 1.0,
    this.spaceBefore = 0,
    this.spaceAfter = 0,
    this.indentLeft = 0,
    this.indentRight = 0,
    this.firstLineIndent = 0,
    this.bullet = false,
    this.numbered = false,
  });

  final String type, alignment;
  final List<NoteSpan> spans;
  final double lineSpacing,
      spaceBefore,
      spaceAfter,
      indentLeft,
      indentRight,
      firstLineIndent;
  final bool bullet, numbered;

  factory NoteBlock.fromJson(Map<String, dynamic> json) => NoteBlock(
    type: json['type'] as String? ?? 'paragraph',
    alignment: json['alignment'] as String? ?? 'left',
    lineSpacing: (json['line_spacing'] as num?)?.toDouble() ?? 1,
    spaceBefore: (json['space_before'] as num?)?.toDouble() ?? 0,
    spaceAfter: (json['space_after'] as num?)?.toDouble() ?? 0,
    indentLeft: (json['indent_left'] as num?)?.toDouble() ?? 0,
    indentRight: (json['indent_right'] as num?)?.toDouble() ?? 0,
    firstLineIndent: (json['first_line_indent'] as num?)?.toDouble() ?? 0,
    bullet: json['bullet'] as bool? ?? false,
    numbered: json['numbered'] as bool? ?? false,
    spans: (json['spans'] as List<dynamic>? ?? const [])
        .map((span) => NoteSpan.fromJson(span as Map<String, dynamic>))
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'type': type,
    'alignment': alignment,
    'line_spacing': lineSpacing,
    'space_before': spaceBefore,
    'space_after': spaceAfter,
    'indent_left': indentLeft,
    'indent_right': indentRight,
    'first_line_indent': firstLineIndent,
    'bullet': bullet,
    'numbered': numbered,
    'spans': spans
        .where((span) => span.text.isNotEmpty)
        .map((span) => span.toJson())
        .toList(),
  };

  String get plainText => spans.map((span) => span.text).join();
}

class NoteAttachment {
  const NoteAttachment({
    required this.id,
    required this.filename,
    required this.mediaType,
    required this.size,
  });
  final int id;
  final String filename;
  final String mediaType;
  final int size;

  factory NoteAttachment.fromJson(Map<String, dynamic> json) => NoteAttachment(
    id: json['id'] as int,
    filename: json['filename'] as String,
    mediaType: json['media_type'] as String,
    size: json['size'] as int,
  );
}

class Note {
  const Note({
    required this.id,
    required this.title,
    required this.content,
    required this.updatedAt,
    required this.taskIds,
    required this.attachments,
  });
  final int id;
  final String title;
  final List<NoteBlock> content;
  final DateTime updatedAt;
  final List<int> taskIds;
  final List<NoteAttachment> attachments;

  factory Note.fromJson(Map<String, dynamic> json) => Note(
    id: json['id'] as int,
    title: json['title'] as String,
    content: (json['content'] as List<dynamic>? ?? const [])
        .map((block) => NoteBlock.fromJson(block as Map<String, dynamic>))
        .toList(),
    updatedAt: DateTime.parse(json['updated_at'] as String),
    taskIds: (json['task_ids'] as List<dynamic>? ?? const []).cast<int>(),
    attachments: (json['attachments'] as List<dynamic>? ?? const [])
        .map((item) => NoteAttachment.fromJson(item as Map<String, dynamic>))
        .toList(),
  );

  String get preview => content
      .map((block) => block.plainText)
      .where((text) => text.isNotEmpty)
      .join(' · ');
}
