String deadlineCountdownLabel(int days) {
  if (days == 0) return 'Сегодня';
  final number = days.abs();
  final word = number % 100 >= 11 && number % 100 <= 14
      ? 'дней'
      : switch (number % 10) {
          1 => 'день',
          2 || 3 || 4 => 'дня',
          _ => 'дней',
        };
  return days > 0
      ? '${word == 'день' ? 'Остался' : 'Осталось'} $number $word'
      : 'Просрочено на $number $word';
}
