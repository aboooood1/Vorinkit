import 'package:flutter/widgets.dart' show TextDirection;

/// Simple map-based localisation for the main app chrome (tabs, home,
/// settings, onboarding, common buttons) in English, Urdu and Arabic.
///
/// Honest scope: tool names, tool descriptions and in-tool screens stay
/// in English for now — Settings says so plainly. Urdu/Arabic are RTL.
class VkStrings {
  final String lang;
  const VkStrings._(this.lang);

  static VkStrings of(String? lang) =>
      VkStrings._(const {'en', 'ur', 'ar'}.contains(lang) ? lang! : 'en');

  bool get isRtl => lang == 'ur' || lang == 'ar';
  TextDirection get direction => isRtl ? TextDirection.rtl : TextDirection.ltr;

  String _pick(String en, String ur, String ar) => switch (lang) {
    'ur' => ur,
    'ar' => ar,
    _ => en,
  };

  // Tabs / chrome
  String get home => _pick('Home', 'ہوم', 'الرئيسية');
  String get tools => _pick('Tools', 'ٹولز', 'الأدوات');
  String get history => _pick('History', 'ہسٹری', 'السجل');
  String get settings => _pick('Settings', 'سیٹنگز', 'الإعدادات');
  String get search => _pick('Search', 'تلاش', 'بحث');
  String get searchHint => _pick(
    'Search 433 tools · 2 need AI pack',
    '433 ٹولز تلاش کریں · 2 کو AI پیک چاہیے',
    'ابحث في 433 أداة · أداتان تحتاجان حزمة الذكاء الاصطناعي',
  );
  String get searchToolsHint =>
      _pick('Search tools', 'ٹولز تلاش کریں', 'ابحث في الأدوات');
  String get private => _pick('Private', 'نجی', 'خاص');
  String get favorites => _pick('FAVORITES', 'پسندیدہ', 'المفضلة');
  String get allTools => _pick('All tools', 'تمام ٹولز', 'كل الأدوات');
  String get all => _pick('All', 'تمام', 'الكل');
  String get clearAll => _pick('Clear all', 'سب صاف کریں', 'مسح الكل');
  String get clear => _pick('Clear', 'صاف کریں', 'مسح');
  String get keep => _pick('Keep', 'رکھیں', 'إبقاء');
  String get cancel => _pick('Cancel', 'منسوخ', 'إلغاء');
  String get delete => _pick('Delete', 'حذف کریں', 'حذف');
  String get back => _pick('Back', 'واپس', 'رجوع');
  String get close => _pick('Close', 'بند کریں', 'إغلاق');
  String get next => _pick('Next', 'اگلا', 'التالي');
  String get skip => _pick('Skip', 'چھوڑیں', 'تخطي');
  String get getStarted => _pick('Get started', 'شروع کریں', 'ابدأ الآن');
  String get newTask => _pick('New task', 'نیا کام', 'مهمة جديدة');
  String get recent => _pick('RECENT', 'حالیہ', 'الأخيرة');
  String get toolsOffline => _pick(
    '433 tools · 2 need AI pack download',
    '433 ٹولز · 2 کو AI پیک ڈاؤن لوڈ چاہیے',
    '433 أداة · أداتان تحتاجان تنزيل حزمة الذكاء الاصطناعي',
  );
  String get headlineA => _pick('Every tool.\n', 'ہر ٹول۔\n', 'كل أداة.\n');
  String get headlineB =>
      _pick('On your phone.', 'آپ کے فون پر۔', 'على هاتفك.');
  String homeSubtitle(bool ads) => ads
      ? _pick(
          'Tools work on your phone; ads need internet, and the AI pack downloads from its official model sources only when you tap Download. Speech tools may use your phone maker’s service. Files are never uploaded.',
          'ٹولز آپ کے فون پر چلتے ہیں؛ اشتہارات کے لیے انٹرنیٹ چاہیے، اور AI پیک صرف تب اپنے سرکاری ماڈل ذرائع سے ڈاؤن لوڈ ہوتا ہے جب آپ ڈاؤن لوڈ دبائیں۔ اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔ فائلیں کبھی اپ لوڈ نہیں ہوتیں۔',
          'تعمل الأدوات على هاتفك؛ تحتاج الإعلانات إلى الإنترنت، وتُنزَّل حزمة الذكاء الاصطناعي من مصادر نماذجها الرسمية فقط عندما تضغط تنزيل. قد تستخدم أدوات الكلام خدمة صانع هاتفك. لا تُرفع ملفاتك أبدًا.',
        )
      : _pick(
          'Tools work on your phone; this version has no ads, and internet is used only when you download the AI pack from its official model sources. Speech tools may use your phone maker’s service. Files are never uploaded.',
          'ٹولز آپ کے فون پر چلتے ہیں؛ اس ورژن میں اشتہارات نہیں، اور انٹرنیٹ صرف تب استعمال ہوتا ہے جب آپ AI پیک اس کے سرکاری ماڈل ذرائع سے ڈاؤن لوڈ کریں۔ اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔ فائلیں کبھی اپ لوڈ نہیں ہوتیں۔',
          'تعمل الأدوات على هاتفك؛ هذا الإصدار بلا إعلانات، ويُستخدم الإنترنت فقط عندما تنزّل حزمة الذكاء الاصطناعي من مصادر نماذجها الرسمية. قد تستخدم أدوات الكلام خدمة صانع هاتفك. لا تُرفع ملفاتك أبدًا.',
        );
  String noMatch(String q) => _pick(
    'No tools match "$q"',
    '"$q" سے کوئی ٹول نہیں ملا',
    'لا توجد أدوات تطابق "$q"',
  );
  String results(int n) =>
      _pick('$n result${n == 1 ? '' : 's'}', '$n نتائج', '$n نتيجة');
  String toolsOnPhone(int n) => _pick(
    '$n tools · on your phone',
    '$n ٹولز · آپ کے فون پر',
    '$n أداة · على هاتفك',
  );
  String get clearSearch => _pick('Clear search', 'تلاش صاف کریں', 'مسح البحث');
  String favoriteTool(String name, bool fav) => fav
      ? _pick(
          'Remove $name from favorites',
          '$name پسندیدہ سے ہٹائیں',
          'إزالة $name من المفضلة',
        )
      : _pick(
          'Add $name to favorites',
          '$name پسندیدہ میں شامل کریں',
          'إضافة $name إلى المفضلة',
        );

  // Tool of the day / tip / packs note
  String get toolOfDay => _pick('Tool of the day', 'آج کا ٹول', 'أداة اليوم');
  String get tipLabel => _pick('Tip', 'مشورہ', 'نصيحة');
  String get packsNote => _pick(
    '2 AI tools need the AI pack download (9.4 MB) — get it here',
    '2 AI ٹولز کے لیے AI پیک ڈاؤن لوڈ (9.4 MB) چاہیے — یہاں سے لیں',
    'أداتا ذكاء اصطناعي تحتاجان تنزيل حزمة الذكاء الاصطناعي (9.4 MB) — احصل عليها هنا',
  );

  List<String> get tips => switch (lang) {
    'ur' => const [
      'کسی ٹول پر ستارہ لگائیں، وہ ہوم پر پسندیدہ میں آ جائے گا۔',
      'تصویر شیئر کرنے سے پہلے Remove EXIF data سے لوکیشن ہٹا دیں۔',
      'حالیہ نتائج History میں ملتے ہیں، اور وہیں سے دوبارہ چلا سکتے ہیں۔',
      'نیچے والا + بٹن حالیہ ٹولز اور کلپ بورڈ سے متن چسپاں کرتا ہے۔',
      'نتائج والی فائلیں Outputs میں رہتی ہیں؛ وہاں سے شیئر یا حذف کریں۔',
      'سیٹنگز میں زمرے اوپر نیچے کریں یا چھپا دیں — ہوم آپ کے مطابق ہوگا۔',
      'زیادہ تر ٹولز مکمل آف لائن چلتے ہیں؛ فائلیں فون سے باہر نہیں جاتیں۔',
    ],
    'ar' => const [
      'ضع نجمة على أي أداة لتظهر في المفضلة على الشاشة الرئيسية.',
      'قبل مشاركة صورة، أزل موقعها بأداة Remove EXIF data.',
      'نتائجك الأخيرة في السجل، ويمكنك إعادة تشغيلها من هناك.',
      'زر + في الأسفل يفتح الأدوات الأخيرة ويلصق النص من الحافظة.',
      'ملفات النتائج تعيش في المخرجات؛ شاركها أو احذفها من هناك.',
      'رتّب الفئات أو أخفِها من الإعدادات لتصبح الرئيسية كما تريد.',
      'معظم الأدوات تعمل دون اتصال تمامًا؛ ملفاتك لا تغادر الهاتف.',
    ],
    _ => const [
      'Star any tool and it appears under Favorites on Home.',
      'Before sharing a photo, strip its location with Remove EXIF data.',
      'Recent results live in History — tap one to run that tool again.',
      'The + button opens recent tools and pastes text from your clipboard.',
      'Result files live in Outputs; share or delete them from there.',
      'Reorder or hide categories in Settings to make Home yours.',
      'Most tools work fully offline; your files never leave the phone.',
    ],
  };

  // History
  String get historySubtitle => _pick(
    'Kept only on this phone. Delete anything, any time.',
    'صرف اس فون پر محفوظ۔ کچھ بھی، کبھی بھی حذف کریں۔',
    'محفوظ على هذا الهاتف فقط. احذف أي شيء في أي وقت.',
  );
  String get historyEmpty => _pick(
    'Nothing yet. Finished tools will appear here.',
    'ابھی کچھ نہیں۔ مکمل ٹولز یہاں نظر آئیں گے۔',
    'لا شيء بعد. ستظهر الأدوات المنتهية هنا.',
  );
  String get searchHistoryHint =>
      _pick('Search history', 'ہسٹری تلاش کریں', 'ابحث في السجل');
  String get scannedCodes =>
      _pick('Scanned codes', 'اسکین شدہ کوڈز', 'الرموز الممسوحة');
  String get clearScans =>
      _pick('Clear scans', 'اسکین صاف کریں', 'مسح عمليات المسح');
  String get clearHistoryTitle =>
      _pick('Clear all history?', 'ساری ہسٹری صاف کریں؟', 'مسح كل السجل؟');
  String get clearHistoryBody => _pick(
    'Tool history on this phone will be deleted.',
    'اس فون کی ٹول ہسٹری حذف ہو جائے گی۔',
    'سيُحذف سجل الأدوات على هذا الهاتف.',
  );
  String get deleteEntry =>
      _pick('Delete entry', 'اندراج حذف کریں', 'حذف الإدخال');
  String get copyScan => _pick('Copy scan', 'اسکین کاپی کریں', 'نسخ المسح');
  String get deleteScan => _pick('Delete scan', 'اسکین حذف کریں', 'حذف المسح');
  String get today => _pick('Today', 'آج', 'اليوم');
  String get noHistoryMatch => _pick(
    'No history matches your search or filter.',
    'آپ کی تلاش یا فلٹر سے کوئی ہسٹری نہیں ملی۔',
    'لا يوجد سجل يطابق بحثك أو عامل التصفية.',
  );

  // Settings
  String get theme => _pick('Theme', 'تھیم', 'المظهر');
  String get themeSubtitle => _pick(
    'System, light or dark ember glass',
    'سسٹم، ہلکی یا گہری ایمبَر گلاس',
    'النظام أو فاتح أو داكن',
  );
  String get themeSystem => _pick('System', 'سسٹم', 'النظام');
  String get themeLight => _pick('Light', 'ہلکی', 'فاتح');
  String get themeDark => _pick('Dark', 'گہری', 'داكن');
  String get language => _pick('Language', 'زبان', 'اللغة');
  String get languageSubtitle => _pick(
    'App screens in English, Urdu or Arabic. Tool names stay in English for now.',
    'ایپ کی اسکرینیں انگریزی، اردو یا عربی میں۔ ٹولز کے نام فی الحال انگریزی میں رہیں گے۔',
    'شاشات التطبيق بالإنجليزية أو الأردية أو العربية. تبقى أسماء الأدوات بالإنجليزية حاليًا.',
  );
  String get haptics => _pick('Haptic ticks', 'ہیپٹک ٹکس', 'اهتزاز اللمس');
  String get hapticsSubtitle => _pick(
    'Small vibration on taps',
    'ٹیپ پر ہلکی وائبریشن',
    'اهتزاز خفيف عند اللمس',
  );
  String get uiSounds => _pick('UI sounds', 'UI آوازیں', 'أصوات الواجهة');
  String get uiSoundsSubtitle => _pick(
    'Small click when switching tabs or opening tools',
    'ٹیب بدلنے یا ٹول کھولنے پر ہلکی کلک',
    'نقرة خفيفة عند تبديل التبويبات أو فتح الأدوات',
  );
  String get reduceMotion =>
      _pick('Reduce motion', 'حرکت کم کریں', 'تقليل الحركة');
  String get reduceMotionSubtitle =>
      _pick('Calmer animations', 'پُرسکون اینیمیشنز', 'رسوم متحركة أهدأ');
  String get outputs => _pick('Outputs', 'آؤٹ پٹس', 'المخرجات');
  String get outputsSubtitle => _pick(
    'Result files saved on this phone',
    'اس فون پر محفوظ نتائج کی فائلیں',
    'ملفات النتائج المحفوظة على هذا الهاتف',
  );
  String get packs => _pick('Extra packs', 'اضافی پیکس', 'الحزم الإضافية');
  String get packsSubtitle => _pick(
    'AI pack (9.4 MB) downloads on tap; Media and Archive are built in',
    'AI پیک (9.4 MB) دبانے پر ڈاؤن لوڈ ہوتا ہے؛ میڈیا اور آرکائیو شامل ہیں',
    'حزمة الذكاء الاصطناعي (9.4 MB) تُنزَّل عند الضغط؛ الوسائط والأرشيف مضمّنان',
  );
  String get customizeHome =>
      _pick('Customize Home', 'ہوم اپنی مرضی کا بنائیں', 'تخصيص الرئيسية');
  String get customizeHomeSubtitle => _pick(
    'Reorder or hide categories',
    'زمرے اوپر نیچے کریں یا چھپائیں',
    'رتّب الفئات أو أخفِها',
  );
  String get privacyPolicy =>
      _pick('Privacy policy', 'پرائیویسی پالیسی', 'سياسة الخصوصية');
  String get privacyPolicySubtitle => _pick(
    'How your files and data are handled',
    'آپ کی فائلیں اور ڈیٹا کیسے سنبھالا جاتا ہے',
    'كيف تُعالج ملفاتك وبياناتك',
  );
  String get privacyOptions =>
      _pick('Privacy options', 'پرائیویسی آپشنز', 'خيارات الخصوصية');
  String get privacyOptionsSubtitle => _pick(
    'Ad consent choices',
    'اشتہار کی رضامندی کے انتخاب',
    'خيارات موافقة الإعلانات',
  );
  String get about =>
      _pick('About Vorinkit', 'Vorinkit کے بارے میں', 'حول Vorinkit');
  String get aboutSubtitle => _pick(
    'Version, tools and publisher',
    'ورژن، ٹولز اور ناشر',
    'الإصدار والأدوات والناشر',
  );
  String aboutBody(bool ads) => ads
      ? _pick(
          '433 tools: 431 work fully on your phone now, and 2 AI tools work after the one-time AI pack download (9.4 MB). Your files are never uploaded. Internet is used by ads and by the AI pack download from its official model sources when you tap Download; speech tools may use your phone maker’s speech service.',
          '433 ٹولز: 431 ابھی مکمل طور پر آپ کے فون پر چلتے ہیں، اور 2 AI ٹولز ایک بار AI پیک ڈاؤن لوڈ (9.4 MB) کے بعد چلتے ہیں۔ آپ کی فائلیں کبھی اپ لوڈ نہیں ہوتیں۔ انٹرنیٹ اشتہارات اور، جب آپ ڈاؤن لوڈ دبائیں، سرکاری ماڈل ذرائع سے AI پیک ڈاؤن لوڈ استعمال کرتے ہیں؛ اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔',
          '433 أداة: 431 تعمل بالكامل على هاتفك الآن، وأداتا ذكاء اصطناعي تعملان بعد تنزيل حزمة الذكاء الاصطناعي مرة واحدة (9.4 MB). لا تُرفع ملفاتك أبدًا. تستخدم الإعلانات الإنترنت، وكذلك تنزيل حزمة الذكاء الاصطناعي من مصادر نماذجها الرسمية عندما تضغط تنزيل؛ وقد تستخدم أدوات الكلام خدمة صانع هاتفك.',
        )
      : _pick(
          '433 tools: 431 work fully on your phone now, and 2 AI tools work after the one-time AI pack download (9.4 MB). Your files are never uploaded. This version has no ads; internet is used only when you download the AI pack from its official model sources, and speech tools may use your phone maker’s speech service.',
          '433 ٹولز: 431 ابھی مکمل طور پر آپ کے فون پر چلتے ہیں، اور 2 AI ٹولز ایک بار AI پیک ڈاؤن لوڈ (9.4 MB) کے بعد چلتے ہیں۔ آپ کی فائلیں کبھی اپ لوڈ نہیں ہوتیں۔ اس ورژن میں اشتہارات نہیں؛ انٹرنیٹ صرف تب استعمال ہوتا ہے جب آپ AI پیک اس کے سرکاری ماڈل ذرائع سے ڈاؤن لوڈ کریں، اور اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔',
          '433 أداة: 431 تعمل بالكامل على هاتفك الآن، وأداتا ذكاء اصطناعي تعملان بعد تنزيل حزمة الذكاء الاصطناعي مرة واحدة (9.4 MB). لا تُرفع ملفاتك أبدًا. هذا الإصدار بلا إعلانات؛ يُستخدم الإنترنت فقط عندما تنزّل حزمة الذكاء الاصطناعي من مصادر نماذجها الرسمية، وقد تستخدم أدوات الكلام خدمة صانع هاتفك.',
        );
  String get licences => _pick(
    'Open-source licences',
    'اوپن سورس لائسنسز',
    'تراخيص المصادر المفتوحة',
  );

  // Customize home
  String get customizeNote => _pick(
    'Hidden categories disappear from Home and the Tools filter. Search still finds every tool.',
    'چھپے زمرے ہوم اور ٹولز فلٹر سے غائب ہو جاتے ہیں۔ تلاش پھر بھی ہر ٹول ڈھونڈ لیتی ہے۔',
    'تختفي الفئات المخفية من الرئيسية وعامل تصفية الأدوات. يبقى البحث يجد كل أداة.',
  );
  String get reset =>
      _pick('Reset to default', 'ڈیفالٹ پر واپس', 'إعادة التعيين');
  String moveUp(String c) =>
      _pick('Move $c up', '$c اوپر کریں', 'نقل $c لأعلى');
  String moveDown(String c) =>
      _pick('Move $c down', '$c نیچے کریں', 'نقل $c لأسفل');
  String showCategory(String c) => _pick('Show $c', '$c دکھائیں', 'إظهار $c');
  String hideCategory(String c) => _pick('Hide $c', '$c چھپائیں', 'إخفاء $c');

  // Outputs
  String get outputsEmpty => _pick(
    'No output files yet. Results you create will appear here.',
    'ابھی کوئی آؤٹ پٹ فائل نہیں۔ آپ کے بنائے نتائج یہاں نظر آئیں گے۔',
    'لا توجد ملفات مخرجات بعد. ستظهر نتائجك هنا.',
  );
  String get outputsNote => _pick(
    'Kept only on this phone. Outputs older than 7 days are deleted automatically — save or share anything you want to keep.',
    'صرف اس فون پر محفوظ۔ 7 دن سے پرانی آؤٹ پٹس خود حذف ہو جاتی ہیں — جو رکھنا ہے اسے محفوظ یا شیئر کر لیں۔',
    'محفوظة على هذا الهاتف فقط. تُحذف المخرجات الأقدم من 7 أيام تلقائيًا — احفظ أو شارك ما تريد الاحتفاظ به.',
  );
  String totalStorage(String size, int n) => _pick(
    '$n file${n == 1 ? '' : 's'} · $size total',
    '$n فائلیں · کل $size',
    '$n ملف · $size إجمالًا',
  );
  String get share => _pick('Share', 'شیئر کریں', 'مشاركة');
  String get openWith =>
      _pick('Open / share', 'کھولیں / شیئر کریں', 'فتح / مشاركة');
  String get saveCopy => _pick('Save a copy', 'کاپی محفوظ کریں', 'حفظ نسخة');
  String get refresh => _pick('Refresh', 'تازہ کریں', 'تحديث');
  String get clearAllOutputsTitle => _pick(
    'Delete all outputs?',
    'ساری آؤٹ پٹس حذف کریں؟',
    'حذف كل المخرجات؟',
  );
  String get clearAllOutputsBody => _pick(
    'Every result file in Outputs will be deleted from this phone. Copies you saved or shared elsewhere are untouched.',
    'آؤٹ پٹس کی ہر نتیجہ فائل اس فون سے حذف ہو جائے گی۔ جو کاپیاں آپ نے کہیں اور محفوظ یا شیئر کیں وہ محفوظ رہیں گی۔',
    'سيُحذف كل ملف نتائج في المخرجات من هذا الهاتف. النسخ التي حفظتها أو شاركتها في مكان آخر لن تتأثر.',
  );
  String deleteFileTitle(String name) =>
      _pick('Delete $name?', '$name حذف کریں؟', 'حذف $name؟');
  String get deleteFileBody => _pick(
    'This output file will be deleted from this phone.',
    'یہ آؤٹ پٹ فائل اس فون سے حذف ہو جائے گی۔',
    'سيُحذف ملف المخرجات هذا من هذا الهاتف.',
  );
  String get outputsLoadError => _pick(
    'Could not read the outputs folder.',
    'آؤٹ پٹس فولڈر نہیں پڑھا جا سکا۔',
    'تعذّرت قراءة مجلد المخرجات.',
  );

  // Packs
  String get packsTitle => packs;
  String get packsIntro => _pick(
    'The AI pack (9.4 MB, two on-device models) downloads from its official model sources only when you tap Download, and every file is checked against its SHA-256 hash before it installs. Media and Archive tools are already built in — nothing to download for them.',
    'AI پیک (9.4 MB، فون پر چلنے والے دو ماڈلز) صرف تب اپنے سرکاری ماڈل ذرائع سے ڈاؤن لوڈ ہوتا ہے جب آپ ڈاؤن لوڈ دبائیں، اور ہر فائل انسٹال ہونے سے پہلے اس کے SHA-256 ہیش سے جانچی جاتی ہے۔ میڈیا اور آرکائیو ٹولز پہلے سے شامل ہیں — ان کے لیے کچھ ڈاؤن لوڈ نہیں کرنا۔',
    'حزمة الذكاء الاصطناعي (9.4 MB، نموذجان على الجهاز) تُنزَّل من مصادر نماذجها الرسمية فقط عندما تضغط تنزيل، ويُتحقق من كل ملف ببصمة SHA-256 قبل تثبيته. أدوات الوسائط والأرشيف مضمّنة أصلًا — لا شيء لتنزيله لها.',
  );
  String get notAvailableYet =>
      _pick('Not available yet', 'ابھی دستیاب نہیں', 'غير متاح بعد');
  String get sizeTbd =>
      _pick('Size TBD', 'سائز: ابھی طے ہونا ہے', 'الحجم: لم يُقرر بعد');
  String get notifyMe => _pick('Notify me', 'مجھے بتائیں', 'أعلمني');
  String get notifyMeSubtitle => _pick(
    'Saved on this phone only — no account, nothing is sent.',
    'صرف اس فون پر محفوظ — کوئی اکاؤنٹ نہیں، کچھ بھیجا نہیں جاتا۔',
    'يُحفظ على هذا الهاتف فقط — بلا حساب، ولا يُرسل شيء.',
  );
  String packToolsCount(int n) =>
      _pick(n == 1 ? '1 tool' : '$n tools', '$n ٹولز', '$n أداة');
  String get toolsUnlocked =>
      _pick('Tools in this pack', 'اس پیک کے ٹولز', 'أدوات هذه الحزمة');

  String get aiPackName => _pick('AI pack', 'AI پیک', 'حزمة الذكاء الاصطناعي');
  String get aiPackBlurb => _pick(
    'On-device AI models for background removal and real detail upscaling (9.4 MB download, once). Models run on the phone; photos are never uploaded.',
    'پس منظر ہٹانے اور اصل تفصیل بڑھانے کے لیے فون پر چلنے والے AI ماڈلز (9.4 MB ڈاؤن لوڈ، ایک بار)۔ ماڈلز فون پر چلتے ہیں؛ تصاویر کبھی اپ لوڈ نہیں ہوتیں۔',
    'نماذج ذكاء اصطناعي على الجهاز لإزالة الخلفية وتكبير التفاصيل الحقيقية (تنزيل 9.4 MB مرة واحدة). تعمل النماذج على الهاتف؛ لا تُرفع الصور أبدًا.',
  );
  String get mediaPackName => _pick('Media pack', 'میڈیا پیک', 'حزمة الوسائط');
  String get mediaPackBlurb => _pick(
    'Video and audio converting/editing is built in, using your phone\'s own codecs plus the LAME MP3 encoder. Nothing to download. A few formats depend on your phone (HEVC/WebM/AVI) and the app says so plainly.',
    'ویڈیو اور آڈیو بدلنا/ایڈٹ کرنا ایپ میں شامل ہے، فون کے اپنے کوڈیکس اور LAME MP3 انکوڈر کے ساتھ۔ کچھ ڈاؤن لوڈ نہیں کرنا۔ چند فارمیٹس فون پر منحصر ہیں (HEVC/WebM/AVI) اور ایپ صاف بتاتی ہے۔',
    'تحويل وتحرير الفيديو والصوت مضمّن في التطبيق باستخدام ترميزات هاتفك ومشفّر LAME MP3. لا شيء للتنزيل. بعض الصيغ تعتمد على الهاتف (HEVC/WebM/AVI) ويخبرك التطبيق بوضوح.',
  );
  String get archivePackName =>
      _pick('Archive pack', 'آرکائیو پیک', 'حزمة الأرشيف');
  String get archivePackBlurb => _pick(
    '7z extraction is built into the app itself, so there is nothing to download for it. ZIP, TAR and GZIP extraction work too.',
    '7z کھولنا ایپ کے اندر شامل ہے، اس لیے اس کے لیے کچھ ڈاؤن لوڈ نہیں کرنا۔ ZIP، TAR اور GZIP کھولنا بھی کام کرتا ہے۔',
    'استخراج 7z مضمّن في التطبيق نفسه، فلا شيء لتنزيله له. استخراج ZIP وTAR وGZIP يعمل أيضًا.',
  );
  String get includedInApp =>
      _pick('Included in app', 'ایپ میں شامل', 'مضمّن في التطبيق');
  String get packNotPublished =>
      _pick('Not published yet', 'ابھی شائع نہیں ہوا', 'لم يُنشر بعد');
  String get packNotPublishedNote => _pick(
    'This pack is not published yet, so there is nothing to download today. No size is promised until it is published.',
    'یہ پیک ابھی شائع نہیں ہوا، اس لیے آج ڈاؤن لوڈ کرنے کو کچھ نہیں۔ شائع ہونے تک کوئی سائز وعدہ نہیں۔',
    'هذه الحزمة لم تُنشر بعد، فلا شيء لتنزيله اليوم. لا يُوعد بأي حجم حتى تُنشر.',
  );
  String get packAvailable => _pick('Available', 'دستیاب', 'متاح');
  String get packInstalled => _pick('Installed', 'انسٹال شدہ', 'مثبّت');
  String get packUpdateAvailable =>
      _pick('Update available', 'اپڈیٹ دستیاب', 'يوجد تحديث');
  String get downloadPack => _pick('Download', 'ڈاؤن لوڈ کریں', 'تنزيل');
  String get updatePack => _pick('Update', 'اپڈیٹ کریں', 'تحديث');
  String get importPack =>
      _pick('Import pack file', 'پیک فائل درآمد کریں', 'استيراد ملف حزمة');
  String get importPackNote => _pick(
    'Already have the pack files? Import a zip containing the two AI model files (u2netp.onnx and realesr-general-x4v3.onnx) from your files instead — each model is hash-checked.',
    'پیک فائلیں پہلے سے موجود ہیں؟ دو AI ماڈل فائلوں (u2netp.onnx اور realesr-general-x4v3.onnx) والی zip اپنی فائلوں سے درآمد کریں — ہر ماڈل ہیش سے جانچا جاتا ہے۔',
    'لديك ملفات الحزمة من قبل؟ استورد ملف zip يحتوي على ملفي نموذج الذكاء الاصطناعي (u2netp.onnx وrealesr-general-x4v3.onnx) من ملفاتك — يُتحقق من بصمة كل نموذج.',
  );
  String get cancelDownload =>
      _pick('Cancel download', 'ڈاؤن لوڈ منسوخ کریں', 'إلغاء التنزيل');
  String downloadingPercent(int percent) => _pick(
    'Downloading… $percent%',
    'ڈاؤن لوڈ ہو رہا ہے… $percent٪',
    'جارٍ التنزيل… $percent٪',
  );
  String get installingPack =>
      _pick('Installing…', 'انسٹال ہو رہا ہے…', 'جارٍ التثبيت…');
  String get checkingPacks => _pick(
    'Checking for packs…',
    'پیکس دیکھے جا رہے ہیں…',
    'جارٍ التحقق من الحزم…',
  );
  String get checkAgain => _pick('Check again', 'دوبارہ دیکھیں', 'تحقق مجددًا');
  String packVersionLabel(String v) =>
      _pick('Version $v', 'ورژن $v', 'الإصدار $v');
  String packInstalledLabel(String v, String size) => _pick(
    'Installed · version $v · $size on this phone',
    'انسٹال شدہ · ورژن $v · اس فون پر $size',
    'مثبّت · الإصدار $v · $size على هذا الهاتف',
  );
  String packUpdateLabel(String installed, String available) => _pick(
    'Version $available is available (you have $installed).',
    'ورژن $available دستیاب ہے (آپ کے پاس $installed ہے)۔',
    'الإصدار $available متاح (لديك $installed).',
  );
  String packNeedsNewerApp(String v) => _pick(
    'Needs Vorinkit $v or newer — update the app first.',
    'Vorinkit $v یا نیا چاہیے — پہلے ایپ اپڈیٹ کریں۔',
    'يحتاج Vorinkit $v أو أحدث — حدّث التطبيق أولًا.',
  );
  String get packReadyNote => _pick(
    'Installed and ready — its tools run on this phone. Delete it any time to free the space.',
    'انسٹال اور تیار ہے — اس کے ٹولز اس فون پر چلتے ہیں۔ جگہ خالی کرنے کے لیے کسی بھی وقت حذف کریں۔',
    'مثبّتة وجاهزة — أدواتها تعمل على هذا الهاتف. احذفها في أي وقت لتحرير المساحة.',
  );
  String deletePackTitle(String name) =>
      _pick('Delete $name?', '$name حذف کریں؟', 'حذف $name؟');
  String deletePackBodyWithSize(String size) => _pick(
    'The downloaded pack ($size) will be deleted from this phone, freeing that space. You can download it again later.',
    'ڈاؤن لوڈ شدہ پیک ($size) اس فون سے حذف ہو جائے گا اور اتنی جگہ خالی ہو جائے گی۔ آپ اسے بعد میں دوبارہ ڈاؤن لوڈ کر سکتے ہیں۔',
    'ستُحذف الحزمة المنزّلة ($size) من هذا الهاتف، مما يحرر تلك المساحة. يمكنك تنزيلها مجددًا لاحقًا.',
  );
  String downloadPackWithSize(String size) =>
      _pick('Download · $size', 'ڈاؤن لوڈ کریں · $size', 'تنزيل · $size');
  String get deletePackBody => _pick(
    'The downloaded pack data will be deleted from this phone. You can download it again later.',
    'ڈاؤن لوڈ شدہ پیک ڈیٹا اس فون سے حذف ہو جائے گا۔ آپ اسے بعد میں دوبارہ ڈاؤن لوڈ کر سکتے ہیں۔',
    'ستُحذف بيانات الحزمة المنزّلة من هذا الهاتف. يمكنك تنزيلها مجددًا لاحقًا.',
  );
  String packDeleted(String name) =>
      _pick('$name deleted.', '$name حذف ہو گیا۔', 'حُذف $name.');
  String packInstalledDone(String name) => _pick(
    '$name installed. Its tools are ready to use.',
    '$name انسٹال ہو گیا۔ اس کے ٹولز استعمال کے لیے تیار ہیں۔',
    'ثُبّتت $name. أدواتها جاهزة للاستخدام.',
  );
  String get unverifiedPackTitle => _pick(
    'Unverified pack file',
    'غیر تصدیق شدہ پیک فائل',
    'ملف حزمة غير موثّق',
  );
  String unverifiedPackBody(String name, String version) => _pick(
    'Vorinkit has no known SHA-256 for $name $version, so this file\'s source cannot be verified. Only import packs you got from official sources.',
    'Vorinkit کے پاس $name $version کا معلوم SHA-256 نہیں، اس لیے اس فائل کا ماخذ تصدیق نہیں ہو سکتا۔ صرف وہ پیکس درآمد کریں جو آپ نے سرکاری ذرائع سے لیے ہوں۔',
    'لا توجد لدى Vorinkit بصمة SHA-256 معروفة لـ $name $version، فلا يمكن التحقق من مصدر هذا الملف. استورد فقط الحزم التي حصلت عليها من مصادر رسمية.',
  );
  String get importAnyway =>
      _pick('Import anyway', 'پھر بھی درآمد کریں', 'استيراد على أي حال');
  String get packErrorNotPublished => _pick(
    'That pack is not published yet, so there is nothing to download today.',
    'وہ پیک ابھی شائع نہیں ہوا، اس لیے آج ڈاؤن لوڈ کرنے کو کچھ نہیں۔',
    'تلك الحزمة لم تُنشر بعد، فلا شيء لتنزيله اليوم.',
  );
  String get packErrorNetwork => _pick(
    'Could not reach the download server. Check your internet connection and try again.',
    'ڈاؤن لوڈ سرور تک رسائی نہیں ہوئی۔ اپنا انٹرنیٹ دیکھیں اور دوبارہ کوشش کریں۔',
    'تعذّر الوصول إلى خادم التنزيل. تحقق من اتصالك بالإنترنت وحاول مجددًا.',
  );
  String packErrorHttp(int code) => _pick(
    'The download server returned HTTP $code. Try again later.',
    'ڈاؤن لوڈ سرور نے HTTP $code دیا۔ بعد میں دوبارہ کوشش کریں۔',
    'أعاد خادم التنزيل الخطأ HTTP $code. حاول لاحقًا.',
  );
  String get packErrorInvalidManifest => _pick(
    'The pack list could not be read, so nothing was downloaded.',
    'پیک فہرست پڑھی نہیں جا سکی، اس لیے کچھ ڈاؤن لوڈ نہیں ہوا۔',
    'تعذّرت قراءة قائمة الحزم، فلم يُنزَّل شيء.',
  );
  String get packErrorHashMismatch => _pick(
    'The file failed its SHA-256 check, so it was not installed. It may be damaged or changed.',
    'فائل SHA-256 جانچ میں ناکام رہی، اس لیے انسٹال نہیں ہوئی۔ یہ خراب یا بدلی ہوئی ہو سکتی ہے۔',
    'فشل الملف في فحص SHA-256، فلم يُثبَّت. قد يكون تالفًا أو معدّلًا.',
  );
  String get packErrorInvalidPack => _pick(
    'That file is not a valid Vorinkit pack, so it was not installed.',
    'وہ فائل درست Vorinkit پیک نہیں، اس لیے انسٹال نہیں ہوئی۔',
    'ذلك الملف ليس حزمة Vorinkit صالحة، فلم يُثبَّت.',
  );
  String get packErrorZipSlip => _pick(
    'That pack contains unsafe file paths, so it was not installed.',
    'اس پیک میں غیر محفوظ فائل راستے ہیں، اس لیے انسٹال نہیں ہوا۔',
    'تحتوي تلك الحزمة على مسارات ملفات غير آمنة، فلم تُثبَّت.',
  );
  String get packErrorCancelled => _pick(
    'Download cancelled. Nothing was installed.',
    'ڈاؤن لوڈ منسوخ ہو گیا۔ کچھ انسٹال نہیں ہوا۔',
    'أُلغي التنزيل. لم يُثبَّت شيء.',
  );
  String get packErrorIo => _pick(
    'Something went wrong saving the pack on this phone. Check free storage and try again.',
    'اس فون پر پیک محفوظ کرنے میں مسئلہ ہوا۔ خالی جگہ دیکھیں اور دوبارہ کوشش کریں۔',
    'حدث خطأ أثناء حفظ الحزمة على هذا الهاتف. تحقق من المساحة الحرة وحاول مجددًا.',
  );

  // Share chooser
  String get shareTitle =>
      _pick('Open with a tool', 'کسی ٹول سے کھولیں', 'افتح بأداة');
  String get shareSubtitle => _pick(
    'Pick what to do with what you shared. It stays on your phone.',
    'منتخب کریں شیئر کی گئی چیز کے ساتھ کیا کرنا ہے۔ یہ آپ کے فون پر ہی رہتی ہے۔',
    'اختر ما تفعله بما شاركته. يبقى على هاتفك.',
  );
  String fileReady(String name) => _pick(
    'File ready: $name — pick it in the tool',
    'فائل تیار ہے: $name — ٹول میں اسے منتخب کریں',
    'الملف جاهز: $name — اختره في الأداة',
  );

  // Onboarding / splash
  String get splashTagline => _pick(
    '433 tools. On your phone.',
    '433 ٹولز۔ آپ کے فون پر۔',
    '433 أداة. على هاتفك.',
  );

  /// (title, body) per onboarding page.
  List<(String, String)> onboardingPages(bool ads) => [
    (
      _pick('433 tools, one app', '433 ٹولز، ایک ایپ', '433 أداة، تطبيق واحد'),
      _pick(
        'PDF, image, audio, QR, OCR, security, converters and more — everything runs on your phone, nothing is uploaded. 2 AI tools need the one-time AI pack download (9.4 MB) first.',
        'PDF، تصویر، آڈیو، QR، OCR، سیکیورٹی، کنورٹرز اور بہت کچھ — سب آپ کے فون پر چلتا ہے، کچھ اپ لوڈ نہیں ہوتا۔ 2 AI ٹولز کے لیے پہلے ایک بار AI پیک ڈاؤن لوڈ (9.4 MB) چاہیے۔',
        'PDF وصور وصوت وQR وOCR وأمان ومحوّلات والمزيد — كل شيء يعمل على هاتفك، ولا يُرفع شيء. أداتا ذكاء اصطناعي تحتاجان أولًا تنزيل حزمة الذكاء الاصطناعي مرة واحدة (9.4 MB).',
      ),
    ),
    (
      _pick('Private by design', 'ڈیزائن سے نجی', 'خاص بالتصميم'),
      ads
          ? _pick(
              'Your files never leave the phone. Internet is used by small banner ads and by the AI pack download from its official model sources when you tap Download — and the speech tools use your phone maker\'s speech service.',
              'آپ کی فائلیں فون سے باہر نہیں جاتیں۔ انٹرنیٹ چھوٹے بینر اشتہارات اور، جب آپ ڈاؤن لوڈ دبائیں، سرکاری ماڈل ذرائع سے AI پیک ڈاؤن لوڈ استعمال کرتے ہیں — اور اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کرتے ہیں۔',
              'ملفاتك لا تغادر الهاتف أبدًا. تستخدم إعلانات البانر الصغيرة الإنترنت، وكذلك تنزيل حزمة الذكاء الاصطناعي من مصادر نماذجها الرسمية عندما تضغط تنزيل — وتستخدم أدوات الكلام خدمة صانع هاتفك.',
            )
          : _pick(
              'This version has no ads. Internet is used only when you download the AI pack from its official model sources, and the speech tools can use your phone maker\'s speech service.',
              'اس ورژن میں اشتہارات نہیں۔ انٹرنیٹ صرف تب استعمال ہوتا ہے جب آپ AI پیک اس کے سرکاری ماڈل ذرائع سے ڈاؤن لوڈ کریں، اور اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔',
              'هذا الإصدار بلا إعلانات. يُستخدم الإنترنت فقط عندما تنزّل حزمة الذكاء الاصطناعي من مصادر نماذجها الرسمية، وقد تستخدم أدوات الكلام خدمة صانع هاتفك.',
            ),
    ),
    (
      _pick(
        'Made for daily use',
        'روزانہ استعمال کے لیے',
        'مصمم للاستخدام اليومي',
      ),
      _pick(
        'Star your favorites, pick up from recents and history, and share or save every result. 433 tools in all: 2 AI tools need the AI pack download (9.4 MB, once); the rest work right away.',
        'پسندیدہ پر ستارہ لگائیں، حالیہ اور ہسٹری سے جاری رکھیں، اور ہر نتیجہ شیئر یا محفوظ کریں۔ کل 433 ٹولز: 2 AI ٹولز کے لیے AI پیک ڈاؤن لوڈ (9.4 MB، ایک بار) چاہیے؛ باقی فوراً چلتے ہیں۔',
        'ضع نجمة على المفضلة، وتابع من الأخيرة والسجل، وشارك أو احفظ كل نتيجة. 433 أداة في المجموع: أداتا ذكاء اصطناعي تحتاجان تنزيل حزمة الذكاء الاصطناعي (9.4 MB مرة واحدة)؛ والباقي يعمل فورًا.',
      ),
    ),
  ];
}
