class TaskTemplate {
  const TaskTemplate({required this.name, required this.titles});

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
