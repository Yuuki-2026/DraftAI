import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/presentation/strings.dart';

const _daysPerWeek = 7;
const _monthsPerYear = 12;

String trashAgeLabel(BuildContext context, DateTime deletedAt, DateTime now) {
  final deleted = _calendarDay(deletedAt);
  final today = _calendarDay(now);
  final days = today.difference(deleted).inDays;
  if (days <= 0) return tr(context, 'Hoy');

  final months = _completedMonths(deleted, today);
  final (count, singular, plural) = switch (months) {
    >= _monthsPerYear => (
      months ~/ _monthsPerYear,
      'Hace 1 año',
      'Hace {n} años',
    ),
    >= 1 => (months, 'Hace 1 mes', 'Hace {n} meses'),
    _ when days >= _daysPerWeek => (
      days ~/ _daysPerWeek,
      'Hace 1 semana',
      'Hace {n} semanas',
    ),
    _ => (days, 'Hace 1 día', 'Hace {n} días'),
  };
  return tr(
    context,
    count == 1 ? singular : plural,
  ).replaceFirst('{n}', '$count');
}

DateTime _calendarDay(DateTime timestamp) {
  final local = timestamp.toLocal();
  // Keep the local date without letting DST affect day counts.
  return DateTime.utc(local.year, local.month, local.day);
}

int _completedMonths(DateTime start, DateTime end) {
  final months =
      (end.year - start.year) * _monthsPerYear + end.month - start.month;
  final anniversaryDay = math.min(
    start.day,
    DateUtils.getDaysInMonth(end.year, end.month),
  );
  return end.day < anniversaryDay ? months - 1 : months;
}
