import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// App language: English or Arabic (right-to-left). Chosen in Map options and
/// kept on the phone; the first time, the phone's own language decides.
class Lang {
  static final notifier = ValueNotifier<bool>(false);

  /// Arabic interface.
  static bool get ar => notifier.value;

  static Future<File> _file() async => File('${(await getApplicationDocumentsDirectory()).path}/language.txt');

  static Future<void> load() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        notifier.value = (await f.readAsString()).trim() == 'ar';
        return;
      }
    } catch (_) {}
    notifier.value = ui.PlatformDispatcher.instance.locale.languageCode == 'ar';
  }

  static Future<void> set(bool arabic) async {
    notifier.value = arabic;
    try {
      await (await _file()).writeAsString(arabic ? 'ar' : 'en');
    } catch (_) {}
  }
}

/// [en] in the current language. {name} placeholders are filled from [args].
String tr(String en, [Map<String, Object?> args = const {}]) {
  var s = Lang.ar ? (_ar[en] ?? en) : en;
  args.forEach((k, v) => s = s.replaceAll('{$k}', '${v ?? ''}'));
  return s;
}

/// "350 m", "1.2 km" (Arabic: "350 م", "1.2 كم").
String fmtDist(double m) {
  if (m >= 1000) return '${(m / 1000).toStringAsFixed(1)} ${Lang.ar ? 'كم' : 'km'}';
  return '${(m / 10).round() * 10} ${Lang.ar ? 'م' : 'm'}';
}

/// "12 min", "1 h 5 min".
String fmtMin(double seconds) {
  final m = (seconds / 60).round();
  final min = Lang.ar ? 'د' : 'min', h = Lang.ar ? 'س' : 'h';
  return m < 60 ? '$m $min' : '${m ~/ 60} $h ${m % 60} $min';
}

/// Spoken-style turn instruction in Arabic, for route servers that only answer
/// in English (Valhalla). [street] may be empty.
String arabicInstruction(String kind, String street, {int exit = 0}) {
  final to = street.isEmpty ? '' : ' إلى $street';
  return switch (kind) {
    'depart' => street.isEmpty ? 'ابدأ القيادة' : 'ابدأ القيادة على $street',
    'arrive' => 'وصلت إلى وجهتك',
    'left' => 'انعطف يساراً$to',
    'right' => 'انعطف يميناً$to',
    'slight_left' => 'اتجه قليلاً لليسار$to',
    'slight_right' => 'اتجه قليلاً لليمين$to',
    'sharp_left' => 'انعطف بحدة لليسار$to',
    'sharp_right' => 'انعطف بحدة لليمين$to',
    'uturn' => 'استدر للخلف$to',
    'roundabout' => exit > 0 ? 'في الدوران، اخرج من المخرج رقم $exit$to' : 'ادخل الدوران$to',
    'ramp' => 'اسلك المطلع$to',
    'merge' => 'اندمج$to',
    _ => street.isEmpty ? 'استمر للأمام' : 'استمر على $street',
  };
}

const _ar = <String, String>{
  // driving bar, banners, route
  'Where to?': 'إلى أين؟',
  'Finding routes…': 'جاري البحث عن طرق…',
  'arrive {t}': 'الوصول {t}',
  'Destination': 'الوجهة',
  'End route': 'إنهاء المسار',
  'Re-centre · {view}': 'إعادة التمركز · {view}',
  'Speed camera {dist}': 'كاميرا سرعة {dist}',
  'here': 'هنا',
  'in {d}': 'بعد {d}',
  'SLOW DOWN': 'خفّف السرعة',
  'km/h': 'كم/س',
  'Map options': 'خيارات الخريطة',
  'Test tools': 'أدوات الاختبار',
  'Move to my location': 'موقعي',
  'Waiting for GPS…': 'في انتظار GPS…',
  'ON FLYOVER': 'على الكوبري',
  'RAMP': 'مطلع',
  'GROUND': 'الأرض',
  'Fastest': 'الأسرع',
  'Shortest': 'الأقصر',
  'Option {n}': 'اختيار {n}',
  'Avoid highways': 'تجنب الطرق السريعة',
  'No live traffic data': 'لا توجد بيانات مرور مباشرة',
  'Traffic is light': 'المرور خفيف',
  '+{n} min because of traffic': '+{n} د بسبب الزحام',
  'Cancel': 'إلغاء',
  'Start': 'ابدأ',
  'New route: {t}, {d}': 'مسار جديد: {t}، {d}',
  'You have arrived at {name}.': 'وصلت إلى {name}.',
  'your destination': 'وجهتك',
  'You have arrived': 'وصلت',
  'Arrive at {name}': 'الوصول إلى {name}',
  'destination': 'الوجهة',
  'Speed camera in {d}': 'كاميرا سرعة بعد {d}',
  'Limit {n} km/h': 'الحد {n} كم/س',
  'Could not get a route: {e}': 'تعذر إيجاد مسار: {e}',
  'No route found': 'لم يتم العثور على مسار',
  'No internet connection. Route search needs mobile data.': 'لا يوجد اتصال بالإنترنت. البحث عن المسار يحتاج بيانات الهاتف.',
  'Secure connection to the route server failed.': 'فشل الاتصال الآمن بخادم المسارات.',
  // location messages
  'Location is turned off. Turn it on in the phone settings.': 'خدمة الموقع مغلقة. شغّلها من إعدادات الهاتف.',
  'Location permission was refused. Allow it in the phone settings.': 'تم رفض إذن الموقع. اسمح به من إعدادات الهاتف.',
  'Finding your location…': 'جاري تحديد موقعك…',
  'Could not get a GPS fix. Try again near a window or outside.': 'تعذر تحديد الموقع. حاول قرب نافذة أو في الخارج.',
  'You are outside the mapped area (Nasr City to New Cairo), so the 3D map around you is empty.':
      'أنت خارج المنطقة المغطاة (من مدينة نصر إلى القاهرة الجديدة)، لذلك الخريطة ثلاثية الأبعاد حولك فارغة.',
  // options sheet
  'MAP LOOK': 'شكل الخريطة',
  'CAMERA': 'الكاميرا',
  'LANGUAGE': 'اللغة',
  '3D buildings': 'مبانٍ ثلاثية الأبعاد',
  'Traffic lights': 'إشارات المرور',
  'Road signs and street names': 'علامات الطريق وأسماء الشوارع',
  'Speed limits, speed cameras, crossings, street-name plates': 'حدود السرعة، كاميرات السرعة، المعابر، لافتات الشوارع',
  'Landmarks': 'المعالم',
  'Malls, hospitals, universities, stations, parks, district names': 'المولات، المستشفيات، الجامعات، المحطات، الحدائق، أسماء الأحياء',
  'Dark, calm colours for driving at night.': 'ألوان داكنة هادئة للقيادة ليلاً.',
  'Light map for daytime.': 'خريطة فاتحة للنهار.',
  'Bright city, 3D car and working 3D traffic lights.': 'مدينة زاهية، سيارة وإشارات مرور ثلاثية الأبعاد.',
  'Dark city with glowing road edges and a neon route; 3D car and lights.': 'مدينة داكنة بحواف طرق مضيئة ومسار نيون؛ سيارة وإشارات ثلاثية الأبعاد.',
  'Soft toy-town colours, pastel buildings; 3D car and lights.': 'ألوان ناعمة كمدينة الألعاب، مبانٍ باستيل؛ سيارة وإشارات ثلاثية الأبعاد.',
  'Night': 'ليلي',
  'Day': 'نهاري',
  'Game': 'لعبة',
  'Neon': 'نيون',
  'Toy': 'ألعاب',
  // camera views
  '3D': 'ثلاثي الأبعاد',
  'Close': 'قريب',
  'Street': 'الشارع',
  'Look ahead': 'رؤية للأمام',
  'Helicopter': 'هليكوبتر',
  'Auto zoom': 'تكبير تلقائي',
  'Overview': 'نظرة عامة',
  'Top-down': 'من أعلى',
  'Standard driving view': 'عرض القيادة العادي',
  'Game camera just behind the car': 'كاميرا لعبة خلف السيارة مباشرة',
  'Very low and close: buildings tower over the car': 'منخفض وقريب جداً: المباني تعلو السيارة',
  'Car at the bottom, long view up the road': 'السيارة بالأسفل، رؤية بعيدة للطريق',
  'High and wide, follows from above': 'عالٍ وواسع، يتبع من الأعلى',
  'Close when slow, wider and further ahead when fast': 'قريب عند البطء، أوسع وأبعد عند السرعة',
  'Flat, heading up, a few km around': 'مسطح، الاتجاه لأعلى، بضعة كيلومترات حولك',
  'Flat, north up': 'مسطح، الشمال لأعلى',
  // test tools
  'POSITION': 'الموقع',
  'Simulated': 'محاكاة',
  'Live GPS': 'GPS مباشر',
  'RECORD': 'تسجيل',
  'Sensor log': 'سجل المستشعرات',
  'Stop sensor log': 'إيقاف السجل',
  'Road capture': 'تصوير الطريق',
  'Stop capture': 'إيقاف التصوير',
  'SENSORS AND DETECTOR': 'المستشعرات والكاشف',
  'Road capture on. Mount the phone facing the road, camera clear of the wipers.': 'تصوير الطريق يعمل. ثبّت الهاتف مواجهاً للطريق بعيداً عن المسّاحات.',
  'Could not start the camera.': 'تعذر تشغيل الكاميرا.',
  // search
  'Place, street, category or عربي': 'مكان، شارع، فئة أو English',
  'Search for your home': 'ابحث عن منزلك',
  'Search for your work': 'ابحث عن عملك',
  'Search for the place to save': 'ابحث عن المكان لحفظه',
  'Home': 'المنزل',
  'Work': 'العمل',
  'Set home': 'حدد المنزل',
  'Set work': 'حدد العمل',
  'SAVED': 'المحفوظة',
  'Add': 'إضافة',
  'Tap the star on any result to save it.': 'اضغط النجمة بجانب أي نتيجة لحفظها.',
  'RECENT': 'الأخيرة',
  'ON THE MAP': 'على الخريطة',
  'NEAREST {cat}': 'الأقرب: {cat}',
  'MORE RESULTS ({src})': 'نتائج أخرى ({src})',
  'Nothing found. Press search on the keyboard to also ask OpenStreetMap.': 'لا توجد نتائج. اضغط بحث في لوحة المفاتيح للبحث في OpenStreetMap أيضاً.',
  'Save': 'حفظ',
  'Save as Home': 'حفظ كمنزل',
  'Save as Work': 'حفظ كعمل',
  'Add to favourites': 'إضافة إلى المفضلة',
  'Saved as {name}': 'تم الحفظ باسم {name}',
  'Name this place': 'سمِّ هذا المكان',
  'Gym, School, Club ...': 'الجيم، المدرسة، النادي ...',
  'Change place': 'تغيير المكان',
  'Remove': 'حذف',
  'Choose a place to save: search, or use where you are now.': 'اختر مكاناً لحفظه: ابحث أو استخدم موقعك الحالي.',
  'Choose your home: search, or use where you are now.': 'اختر منزلك: ابحث أو استخدم موقعك الحالي.',
  'Choose your work: search, or use where you are now.': 'اختر عملك: ابحث أو استخدم موقعك الحالي.',
  'Use where I am now': 'استخدم موقعي الحالي',
  'Saved place': 'مكان محفوظ',
  'Dropped pin': 'دبوس',
  'Point': 'نقطة',
  // categories
  'Petrol': 'بنزينة',
  'Pharmacy': 'صيدلية',
  'ATM': 'صراف آلي',
  'Bank': 'بنك',
  'Hospital': 'مستشفى',
  'Restaurant': 'مطعم',
  'Café': 'كافيه',
  'Mall': 'مول',
  'Supermarket': 'سوبرماركت',
  'Parking': 'جراج',
  'Mosque': 'مسجد',
  'Hotel': 'فندق',
  // car screen
  'Open Cairo Nav on your iPhone to start': 'افتح Cairo Nav على الآيفون للبدء',
};
