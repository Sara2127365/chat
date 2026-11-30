class DateFormatter {
  static const List<String> _arabicDays = [
    'الاثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
    'الأحد',
  ];

  static const List<String> _arabicMonths = [
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر',
  ];

  /// تنسيق الوقت والتاريخ باليوم والساعة بالتوقيت المحلي الفعلي (تحويل توقيت السيرفر UTC إلى Local)
  static String formatDateTime({dynamic time, dynamic date, dynamic createdAt}) {
    DateTime? localDateTime;

    // 1. فحص حقل createdAt أو date إن وجد (مثل ISO string بتوقيت UTC)
    final dateString = createdAt?.toString() ?? date?.toString();
    if (dateString != null && dateString.isNotEmpty) {
      try {
        final parsed = DateTime.tryParse(dateString);
        if (parsed != null) {
          localDateTime = parsed.toLocal();
        }
      } catch (_) {}
    }

    final rawTime = time?.toString().trim() ?? '';

    // 2. إذا كان وقت السيرفر بنص مثل "11:48 AM":
    // سيرفر الـ API يعمل بتوقيت UTC العالمي، فنحوله للتوقيت المحلي للجهاز (+2 ساعات)
    if (localDateTime == null && rawTime.isNotEmpty) {
      localDateTime = _parseServerUtcTimeToLocal(rawTime);
    }

    // 3. للرسائل اللحظية الجديدة: نأخذ الوقت الفعلي للجهاز
    localDateTime ??= DateTime.now();

    // 4. تحديد اسم اليوم (اليوم، أمس، أو اسم اليوم)
    final now = DateTime.now();
    final isToday = localDateTime.year == now.year &&
        localDateTime.month == now.month &&
        localDateTime.day == now.day;
    final isYesterday = localDateTime.year == now.year &&
        localDateTime.month == now.month &&
        localDateTime.day == now.day - 1;

    String dayLabel;
    if (isToday) {
      dayLabel = 'اليوم';
    } else if (isYesterday) {
      dayLabel = 'أمس';
    } else if (now.difference(localDateTime).inDays < 7) {
      dayLabel = _arabicDays[localDateTime.weekday - 1];
    } else {
      dayLabel = '${localDateTime.day} ${_arabicMonths[localDateTime.month - 1]}';
    }

    final int rawHour = localDateTime.hour;
    final int hour = rawHour == 0 ? 12 : (rawHour > 12 ? rawHour - 12 : rawHour);
    final String formattedHour = hour.toString().padLeft(2, '0');
    final String formattedMinute = localDateTime.minute.toString().padLeft(2, '0');
    final String period = rawHour >= 12 ? 'م' : 'ص';

    return '$dayLabel $formattedHour:$formattedMinute $period';
  }

  /// تحويل وقت السيرفر العالمي (UTC) إلى التوقيت المحلي الفعلي للجهاز
  static DateTime? _parseServerUtcTimeToLocal(String rawTime) {
    try {
      final clean = rawTime.trim().toUpperCase();
      final isPm = clean.contains('PM') || clean.contains('م');
      final isAm = clean.contains('AM') || clean.contains('ص');

      final timePart = clean.replaceAll(RegExp(r'[^\d:]'), '').trim();
      final parts = timePart.split(':');
      if (parts.length >= 2) {
        var hour = int.parse(parts[0]);
        final minute = int.parse(parts[1]);

        if (isPm && hour < 12) hour += 12;
        if (isAm && hour == 12) hour = 0;

        final now = DateTime.now();
        // السيرفر يخزن الأوقات بـ UTC (غرينتش):
        final utcDateTime = DateTime.utc(now.year, now.month, now.day, hour, minute);
        // تحويله للتوقيت المحلي للجهاز (مثلاً إضافة ساعتين في مصر):
        return utcDateTime.toLocal();
      }
    } catch (_) {}
    return null;
  }
}
