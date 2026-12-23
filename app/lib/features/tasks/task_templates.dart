class TaskTemplate {
  const TaskTemplate({this.id, required this.name, required this.titles});

  final int? id;

  factory TaskTemplate.fromJson(Map<String, dynamic> json) => TaskTemplate(
    id: json['id'] as int,
    name: json['name'] as String,
    titles: (json['titles'] as List).cast<String>(),
  );

  final String name;
  final List<String> titles;
}

const taskTemplates = [
  TaskTemplate(
    name: 'Собрать вещи в путешествие',
    titles: [
      'Проверить документы',
      'Подготовить билеты',
      'Собрать одежду',
      'Положить зарядные устройства',
      'Собрать аптечку',
    ],
  ),
  TaskTemplate(
    name: 'Подготовиться к экзамену',
    titles: [
      'Составить список тем',
      'Повторить конспекты',
      'Решить пробный вариант',
      'Проверить ошибки',
    ],
  ),
];
