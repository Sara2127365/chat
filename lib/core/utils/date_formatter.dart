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

  /// تنسيق الوقت والتاريخ باليوم والساعة بدقة وبدون أي تقديم أو تأخير زمني
  static String formatDateTime({dynamic time, dynamic date, dynamic createdAt}) {
    final rawTime = time?.toString().trim() ?? '';

    // 1. تحديد اسم اليوم (اليوم، أمس، اسم اليوم)
    String dayLabel = 'اليوم';
    final dateString = createdAt?.toString() ?? date?.toString();
    if (dateString != null && dateString.isNotEmpty) {
      try {
        final parsedDate = DateTime.tryParse(dateString);
        if (parsedDate != null) {
          final now = DateTime.now();
          final isToday = parsedDate.year == now.year &&
              parsedDate.month == now.month &&
              parsedDate.day == now.day;
          final isYesterday = parsedDate.year == now.year &&
              parsedDate.month == now.month &&
              parsedDate.day == now.day - 1;

          if (isToday) {
            dayLabel = 'اليوم';
          } else if (isYesterday) {
            dayLabel = 'أمس';
          } else if (now.difference(parsedDate).inDays < 7) {
            dayLabel = _arabicDays[parsedDate.weekday - 1];
          } else {
            dayLabel = '${parsedDate.day} ${_arabicMonths[parsedDate.month - 1]}';
          }
        }
      } catch (_) {}
    }

    // 2. إذا كان الـ API يرسل الوقت جاهزاً (مثال: "11:57 AM" أو "12:14 PM")
    // نحافظ على الوقت الحقيقي القادم من الـ API بالساعة والدقيقة تماماً دون تعديل الساعة
    if (rawTime.isNotEmpty) {
      final convertedTime = _convertAmPm(rawTime);
      if (convertedTime.contains('اليوم') ||
          convertedTime.contains('أمس') ||
          _arabicDays.any((d) => convertedTime.contains(d))) {
        return convertedTime;
      }
      return '$dayLabel $convertedTime';
    }

    // 3. للرسائل الجديدة المرسلة حالياً: نأخذ وقت الجهاز الحقيقي اللحظي
    final now = DateTime.now();
    final hour = now.hour == 0 ? 12 : (now.hour > 12 ? now.hour - 12 : now.hour);
    final minute = now.minute.toString().padLeft(2, '0');
    final period = now.hour >= 12 ? 'م' : 'ص';
    return '$dayLabel $hour:$minute $period';
  }

  /// تحويل AM/PM إلى ص/م
  static String _convertAmPm(String timeStr) {
    var result = timeStr.trim();
    if (result.contains('AM')) {
      result = result.replaceAll('AM', 'ص').trim();
    } else if (result.contains('PM')) {
      result = result.replaceAll('PM', 'م').trim();
    } else if (result.contains('am')) {
      result = result.replaceAll('am', 'ص').trim();
    } else if (result.contains('pm')) {
      result = result.replaceAll('pm', 'م').trim();
    }
    return result;
  }
}
