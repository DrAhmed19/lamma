import 'package:flutter/material.dart';

import '../net/room.dart';
import '../ui/icons.dart';
import 'connect4.dart';
import 'domino.dart';
import 'draw.dart';
import 'hazura.dart';
import 'hockey.dart';
import 'math.dart';
import 'ship.dart';
import 'memory.dart';
import 'muhaibes.dart';
import 'pigeon.dart';
import 'quiz.dart';
import 'reaction.dart';
import 'soccer.dart';
import 'tug.dart';
import 'spy.dart';
import 'whois.dart';
import 'xo.dart';

class GameInfo {
  const GameInfo({
    required this.id,
    required this.title,
    required this.tagline,
    required this.howTo,
    required this.minPlayers,
    required this.maxPlayers,
    required this.colors,
    required this.icon,
    this.online,
    this.local = true,
    this.quick = true,
    this.counts,
    this.levels,
    this.play,
    this.teamsAt = const [],
  });

  /// نظام المستويات: شرح سطر لكل مستوى (سهل، متوسط، صعب). إذا موجود، "على هذا الجهاز"
  /// يفتح شاشة البداية (المستوى + منو يلعب ويا الكمبيوتر) بدل عادي/مجنون.
  final List<String>? levels;

  /// تشغيل على هذا الجهاز بمستوى وتشكيلة (bots[i] = المقعد i كمبيوتر)
  final Widget Function(int level, List<bool> bots)? play;

  /// أعداد اللاعبين اللي تصير بيها فرق (الدومينو: 4)
  final List<int> teamsAt;

  /// أعداد اللاعبين المسموحة إذا مو كل الأعداد بين الأقل والأكثر (الدومينو: 2 أو 4)
  final List<int>? counts;


  List<int> get allowedCounts => counts ?? [for (var k = minPlayers; k <= maxPlayers; k++) k];
  bool fits(int n) => allowedCounts.contains(n);

  /// تنلعب "على هذا الجهاز"؟ (المحيبس لا: بيها أسرار بين الفريقين)
  final bool local;

  /// تظهر بـ"لمّة جديدة" (اللعب ويا الغرباء)؟ الألعاب الاجتماعية لا.
  final bool quick;

  final String id;
  final String title;
  final String tagline;
  final String howTo;
  final int minPlayers;
  final int maxPlayers;
  final List<Color> colors;
  final CustomPainter Function() icon;



  /// اللعب أونلاين (كل واحد بتلفونه). إذا null اللعبة بعدها ما تدعم الأونلاين.
  final Widget Function(RoomConn room)? online;

  String get playersLabel => minPlayers == maxPlayers
      ? 'لاعبان'
      : counts != null
          ? '${counts!.join(' أو ')} لاعبين'
          : 'من $minPlayers إلى $maxPlayers لاعبين';
}

GameInfo? gameById(String? id) => games.where((g) => g.id == id).firstOrNull;

final games = <GameInfo>[
  GameInfo(
    id: 'pigeon',
    title: 'الحمامة',
    tagline: 'صوّب واصطد الحمامة',
    howTo: 'لكل لاعب مقلاع في زاويته. اسحب إلى الخلف ثم اترك لترمي الحجارة على الحمامة. أول من يصل إلى 10 إصابات يفوز.',
    minPlayers: 2,
    maxPlayers: 4,
    colors: const [Color(0xFF2EB8E6), Color(0xFF0B4566)],
    icon: PigeonIcon.new,
    levels: const [
      'حمام فقط بسرعة هادئة. أول من يصل 10 نقاط يفوز.',
      'حمامة ذهبية بنقطتين، وغراب يخصم نقطة، وصناديق قوى، والوقت دقيقة واحدة.',
      'كل ما سبق، والطيور أسرع بكثير. والكمبيوتر بأقوى حالاته.',
    ],
    play: (level, bots) => PigeonGame(players: bots.length, level: level, bots: bots),
    online: (room) => PigeonGame(players: room.seats.length, crazy: room.level >= 1, room: room),
  ),
  GameInfo(
    id: 'quiz',
    title: 'سؤال وجواب',
    tagline: 'من يعرف أكثر؟',
    howTo: 'عشرة أسئلة في المعلومات العامة. اختر الإجابة الصحيحة قبل انتهاء الوقت. كل إجابة صحيحة بنقطة، وأسرع إجابة صحيحة تحصل على نقطة إضافية.',
    minPlayers: 2,
    maxPlayers: 4,
    colors: const [Color(0xFF8B5CF6), Color(0xFF3B1C8C)],
    icon: QuizIcon.new,
    levels: const [
      'عشرة أسئلة، والكمبيوتر هادئ ويغلط كثيرًا.',
      'عشرة أسئلة بنقاط السرعة. الكمبيوتر يعرف أغلب الأجوبة.',
      'الجواب الخاطئ ينقص نقطة! والكمبيوتر سريع ودقيق.',
    ],
    play: (level, bots) => QuizGame(players: bots.length, level: level, bots: bots),
    online: (room) => QuizGame(players: room.seats.length, room: room),
  ),
  GameInfo(
    id: 'domino',
    title: 'الدومينو',
    tagline: 'صفّ القطع وخلّصها أولًا',
    howTo: 'كل لاعب معه 7 قطع. ضع قطعة يطابق أحد رقميها طرف السلسلة. من ينهي قطعه أولًا يأخذ مجموع نقاط قطع خصومه، '
        'وإذا أُغلقت اللعبة يأخذ صاحب المجموع الأقل. اسحب من المخزن إذا لم تجد قطعة مناسبة. بأربعة لاعبين كل واحد لنفسه، ولكل لاعب نقاطه. '
        'اختر المستوى قبل اللعب: السهل هو الدومينو العائلي، والمتوسط والصعب «الخمسات».',
    minPlayers: 2,
    maxPlayers: 4,
    counts: const [2, 4],
    colors: const [Color(0xFF1F8A63), Color(0xFF0B3A2A)],
    icon: DominoIcon.new,
    levels: const [
      'الدومينو العائلي: السلسلة بجهتين، والنقاط آخر الجولة، والفوز عند 50. الأحجار الصالحة تضوي.',
      'الخمسات: أول دبل يتفرّع لأربع جهات، وكل ما صار مجموع الأطراف 5 أو 10 أو 15... تاخذه نقاط فورًا. الفوز عند 100.',
      'الخمسات حتى 200، بدون إضاءة للأحجار الصالحة، والدور 15 ثانية بس. والكمبيوتر بأقوى حالاته.',
    ],
    play: (level, bots) => DominoGame(players: bots.length, level: level, bots: bots),
    online: (room) => DominoGame(players: room.seats.length, long: room.crazy, room: room),
  ),
  GameInfo(
    id: 'muhaibes',
    title: 'المحيبس',
    tagline: 'وين المحبس؟',
    howTo: 'فريقان. الفريق الذي معه المحبس يخبّئه في إحدى القبضات، وقائد الفريق الآخر يبحث عنه: '
        '«طالعة» تفتح قبضة فارغة، و«بات» تعني أن المحبس هنا. إذا أصاب في «بات» أخذ فريقه نقاطًا '
        'بعدد القبضات المغلقة الباقية وانتقل المحبس إليهم، وإذا أخطأ أخذ الفريق الآخر النقاط. أول فريق يصل إلى 15 يفوز. '
        'كل لاعب على هاتفه.',
    minPlayers: 4,
    maxPlayers: 8,
    colors: const [Color(0xFFC2185B), Color(0xFF4A1030)],
    icon: MuhaibesIcon.new,
    levels: const [
      'وقت أطول للتخبئة والتخمين، مناسب للعائلة.',
      'الوقت العادي: 20 ثانية للتخبئة و15 لكل حركة.',
      'وقت قصير جدًا: 12 ثانية للتخبئة و9 لكل حركة. فكّر بسرعة!',
    ],
    online: (room) => MuhaibesGame(room: room),
    local: false,
    quick: false,
  ),
  GameInfo(
    id: 'whois',
    title: 'منو بينا؟',
    tagline: 'من الأنسب لهذا اللقب؟',
    howTo: 'في كل جولة سؤال مضحك، والكل يصوّت سرًّا على لاعب يراه الأنسب (لا يمكنك التصويت لنفسك). '
        'بعد الكشف ينال الأكثر أصواتًا لقب الجولة، وفي النهاية يحصل كل لاعب على لقبه. '
        'بدون نقاط، للضحك فقط. كل لاعب على هاتفه.',
    levels: const [
      '6 أسئلة و20 ثانية للتصويت، والأصوات سرية.',
      '8 أسئلة و15 ثانية للتصويت، والأصوات سرية.',
      '10 أسئلة و12 ثانية فقط، ويُكشف من صوّت لمن!',
    ],
    minPlayers: 3,
    maxPlayers: 8,
    colors: const [Color(0xFF2E8BFF), Color(0xFF14295E)],
    icon: WhoisIcon.new,
    online: (room) => WhoisGame(room: room),
    local: false,
    quick: false,
  ),
  GameInfo(
    id: 'draw',
    title: 'سباق الرسم',
    tagline: 'ارسمها وخلّيهم يعرفونها',
    howTo: 'في كل دور يصبح لاعب رسّامًا: يختار كلمة من ثلاث ويرسمها، والرسمة تظهر عند الجميع لحظة بلحظة. '
        'البقية يكتبون تخميناتهم، وأول من يعرفها يأخذ نقاطًا أكثر، والرسّام يأخذ نقطتين عن كل من عرفها. '
        'لا تهمّ الأخطاء الإملائية البسيطة. يرسم كل لاعب مرة (ومرتين إذا كنتم 3 أو 4). كل لاعب على هاتفه.',
    levels: const [
      'كلمات سهلة، و80 ثانية للرسم، والحرف الأول ظاهر من البداية.',
      'كلمات أصعب قليلًا، و60 ثانية، والحرف الأول يظهر في منتصف الوقت.',
      'كلمات صعبة (مشاعر ومهن وأماكن)، و45 ثانية فقط، وبدون تلميح.',
    ],
    minPlayers: 3,
    maxPlayers: 8,
    colors: const [Color(0xFFF59E0B), Color(0xFF7A4A05)],
    icon: DrawIcon.new,
    online: (room) => DrawGame(room: room),
    local: false,
    quick: false,
  ),
  GameInfo(
    id: 'hazura',
    title: 'حزورة الكلمة',
    tagline: 'صِفها ولا تقلها!',
    howTo: 'فريقان. في كل دور يرى لاعب واحد كلمة ويصفها لفريقه بصوته دون أن يقولها، وفريقه يخمّن بصوت عالٍ. '
        'إذا عرفوها يضغط «صح» ويأخذون نقطة، أو «تخطّي» لكلمة أخرى. الفريق الآخر يرى الكلمة والكلمات الممنوعة، '
        'وإذا قالها الواصف يضغطون «مخالفة» فتُلغى الكلمة. يصف كل لاعب مرة على الأقل، والفريق الأكثر نقاطًا يفوز. كل لاعب على هاتفه.',
    levels: const [
      '90 ثانية لكل دور، ولا كلمات ممنوعة: صِف كما تشاء.',
      '60 ثانية، ومع كل كلمة 3 كلمات ممنوعة يراقبها الفريق الآخر.',
      '45 ثانية، والمخالفة تنقص نقطة، والتخطّي 3 مرات فقط في الدور.',
    ],
    minPlayers: 4,
    maxPlayers: 8,
    colors: const [Color(0xFF14B8A6), Color(0xFF0B4F49)],
    icon: HazuraIcon.new,
    online: (room) => HazuraGame(room: room),
    local: false,
    quick: false,
  ),
  GameInfo(
    id: 'spy',
    title: 'الجاسوس',
    tagline: 'من بينكم لا يعرف المكان؟',
    howTo: 'الجميع يعرف المكان إلا الجاسوس. اجلسوا معًا واسألوا بعضكم بصوتكم أسئلة عن المكان دون ذكره: '
        'من عليه الدور يسأل أي لاعب، ثم يسأل ذلك اللاعب غيره. يمكن لأي لاعب طلب التصويت. '
        'إذا كشفتم الجاسوس فله حزرة واحدة للمكان. ينال الجاسوس نقطتين إن نجا أو حزر، والباقون نقطة إن كشفوه. كل لاعب على هاتفه.',
    levels: const [
      '10 دقائق للأسئلة، والجاسوس يختار المكان من 8 أماكن فقط.',
      '8 دقائق، والجاسوس يختار من 12 مكانًا.',
      '6 دقائق، و16 مكانًا، وجاسوسان إذا كنتم 6 أو أكثر!',
    ],
    minPlayers: 3,
    maxPlayers: 8,
    colors: const [Color(0xFFC0392B), Color(0xFF3A0F0A)],
    icon: SpyIcon.new,
    online: (room) => SpyGame(room: room),
    local: false,
    quick: false,
  ),
  GameInfo(
    id: 'ship',
    title: 'سفينة الكنز',
    tagline: 'طاقم واحد وكنز واحد',
    howTo: 'لعبة تعاونية: كلكم على سفينة واحدة ولكل واحد دور. الدفة توجّه، والمجاديف تسرّع، '
        'والمراقب وحده يرى الصخور البعيدة خلف الضباب فينبّه الباقين، والإصلاح يسدّ الثقوب قبل أن تغرق السفينة. '
        'اعبروا 5 مراحل لتصلوا إلى الكنز، وتكلموا مع بعض!',
    levels: const [
      'صخور قليلة والماء يدخل ببطء.',
      'صخور أكثر وثقوب أخطر.',
      'نهر مزدحم بالصخور وتيار يسحب السفينة يمينًا ويسارًا.',
    ],
    minPlayers: 2,
    maxPlayers: 4,
    colors: const [Color(0xFF1E88C8), Color(0xFF0B3D63)],
    icon: ShipIcon.new,
    local: false,
    quick: false,
    online: (room) => ShipGame(room: room),
  ),
  GameInfo(
    id: 'math',
    title: 'سباق الحساب',
    tagline: 'من الأسرع في الحساب؟',
    howTo: 'تظهر مسألة وأربعة أجوبة، وأول من يختار الجواب الصحيح يأخذ نقطة. انتبه: الجواب الخاطئ يجمّدك 3 ثوانٍ! '
        'المسائل تصعب كلما تقدّم المتصدّر، وأول من يصل إلى 10 نقاط يفوز.',
    levels: const [
      'جمع وطرح فقط.',
      'ضرب وقسمة مع الجمع والطرح.',
      'كل العمليات مع أقواس وأرقام أكبر. والكمبيوتر سريع جدًا.',
    ],
    minPlayers: 2,
    maxPlayers: 8,
    colors: const [Color(0xFF0EA5E9), Color(0xFF0B4F72)],
    icon: MathIcon.new,
    play: (level, bots) => MathGame(level: level, bots: bots),
    online: (room) => MathGame(room: room),
  ),
  GameInfo(
    id: 'memory',
    title: 'ذاكرة الصور',
    tagline: 'تذكّر مكان كل صورة',
    howTo: 'كروت مقلوبة، وفي دورك تقلب كارتين. إذا كانت الصورتان متشابهتين تأخذ نقطة وتلعب مرة أخرى، '
        'وإلا تنقلبان من جديد وينتقل الدور. ركّز وتذكّر أماكن الصور! من يجمع أزواجًا أكثر يفوز.',
    levels: const [
      '16 كارتًا (4×4): 8 أزواج.',
      '36 كارتًا (6×6): 18 زوجًا.',
      '64 كارتًا (8×8): 32 زوجًا، ويمكنك التكبير بإصبعين. والكمبيوتر لا ينسى تقريبًا.',
    ],
    minPlayers: 2,
    maxPlayers: 4,
    colors: const [Color(0xFF6C5CE7), Color(0xFF2B1F7A)],
    icon: MemoryIcon.new,
    play: (level, bots) => MemoryGame(level: level, bots: bots),
    online: (room) => MemoryGame(room: room),
  ),
  GameInfo(
    id: 'soccer',
    title: 'كرة قدم صغيرة',
    tagline: 'سجّل في مرمى الخصم',
    howTo: 'ملعب من فوق، وكل لاعب دائرة بلونه. اسحب إصبعك لتحريك لاعبك واضرب الكرة نحو مرمى الخصم: '
        'كلما كانت حركتك أسرع كانت الضربة أقوى. أول من يسجّل 5 أهداف يفوز. لاعبان (واحد ضد واحد) أو أربعة (اثنان ضد اثنين).',
    levels: const [
      'مرمى عريض وبدون وقت: أول من يسجّل 5 أهداف يفوز.',
      'مرمى أصغر و3 دقائق. إذا تعادلتم فالهدف الذهبي يحسمها.',
      'حارس آلي لكل فريق يدافع عن مرماه، و3 دقائق. والكمبيوتر بأقوى حالاته.',
    ],
    minPlayers: 2,
    maxPlayers: 4,
    counts: const [2, 4],
    teamsAt: const [4],
    colors: const [Color(0xFF3BAA4E), Color(0xFF145A24)],
    icon: SoccerIcon.new,
    play: (level, bots) => SoccerGame(level: level, bots: bots),
    online: (room) => SoccerGame(room: room),
  ),
  GameInfo(
    id: 'hockey',
    title: 'الهوكي',
    tagline: 'دافع عن مرماك وسجّل',
    howTo: 'حرّك مضربك بإصبعك في نصفك من الشاشة، واضرب القرص نحو مرمى خصمك. أول من يسجّل 7 أهداف يفوز.',
    minPlayers: 2,
    maxPlayers: 2,
    colors: const [Color(0xFF1E6BFF), Color(0xFF0B2A6B)],
    icon: HockeyIcon.new,
    levels: const [
      'الطاولة العادية: سجّل 7 أهداف قبل خصمك.',
      'تظهر مصدّات برتقالية بنص الطاولة وتختفي بالتناوب، والقرص يرتد عنها.',
      'المصدّات، والقرص يزداد سرعة مع كل ضربة. والكمبيوتر بأقوى حالاته.',
    ],
    play: (level, bots) => HockeyGame(level: level, bots: bots),
    online: (room) => HockeyGame(room: room),
  ),
  GameInfo(
    id: 'reaction',
    title: 'أسرع إصبع',
    tagline: 'لا تضغط قبل اللون الأخضر!',
    howTo: 'انتظر حتى تصبح الدائرة في المنتصف خضراء، ثم اضغط بأسرع ما يمكن. إذا ضغطت قبلها تخرج من الجولة. احذر من اللون البرتقالي فهو خدعة! أول من يصل إلى 5 نقاط يفوز.',
    minPlayers: 2,
    maxPlayers: 4,
    colors: const [Color(0xFF16B46A), Color(0xFF0A4A33)],
    icon: ReactionIcon.new,
    levels: const [
      'اضغط لمّا تصير الدائرة خضراء. بدون خدع، والكمبيوتر بطيء.',
      'أحيانًا تظهر دائرة برتقالية خدعة، والضغط عليها يخرجك من الجولة.',
      'الخدع كثيرة، والكمبيوتر سريع جدًا.',
    ],
    play: (level, bots) => ReactionGame(players: bots.length, level: level, bots: bots),
    online: (room) => ReactionGame(players: room.seats.length, room: room),
  ),
  GameInfo(
    id: 'tug',
    title: 'شدّ الحبل',
    tagline: 'اضغط أسرع من خصمك',
    howTo: 'اضغط على الشاشة بأسرع ما تستطيع. كل ضغطة تسحب الحبل نحوك، ومن يوصل الحبل إلى خطّه يفوز.',
    minPlayers: 2,
    maxPlayers: 2,
    colors: const [Color(0xFFFF5A5F), Color(0xFF7A1630)],
    icon: TugIcon.new,
    levels: const [
      'اضغط بأسرع ما تقدر. كل ضغطة تسحب الحبل نحوك.',
      'تظهر لحظات «توقف!» بين الحين والآخر: من يضغط فيها يرجع الحبل إلى الخلف!',
      '«توقف!» تأتي أكثر وأسرع، والكمبيوتر يضغط بسرعة كبيرة.',
    ],
    play: (level, bots) => TugGame(level: level, bots: bots),
    online: (room) => TugGame(room: room),
  ),
  GameInfo(
    id: 'connect4',
    title: 'أربعة في صف',
    tagline: 'رتّب أربعًا قبل خصمك',
    howTo: 'بالتناوب، اختر عمودًا لتُسقط قطعتك فيه. أول من يصفّ أربع قطع في خط واحد (عمودي أو أفقي أو مائل) يفوز.',
    minPlayers: 2,
    maxPlayers: 2,
    colors: const [Color(0xFFFFB627), Color(0xFF7A4A06)],
    icon: Connect4Icon.new,
    levels: const [
      'أربعة بالصف العادية: اصفّ أربع قطع في خط واحد.',
      'قنبلة واحدة لكل لاعب: تنزل وتنفجر وتمسح القطع اللي حولها، وتتغير اللوحة كلها!',
      '«اسحب من تحت»: بدل الإسقاط تگدر تسحب قطعتك من أسفل أي عمود، فتنزل الباقي. حتى الخصم ممكن يفوز بحركتك.',
    ],
    play: (level, bots) => Connect4Game(level: level, bots: bots),
    online: (room) => Connect4Game(room: room),
  ),
  GameInfo(
    id: 'xo',
    title: 'إكس أو',
    tagline: 'اللعبة الكلاسيكية',
    howTo: 'بالتناوب، يضع كل لاعب علامته. أول من يصفّ ثلاث علامات في خط واحد يفوز.',
    minPlayers: 2,
    maxPlayers: 2,
    colors: const [Color(0xFF8B6CFF), Color(0xFF34207A)],
    icon: XoIcon.new,
    levels: const [
      'إكس أو العادية: صفّ ثلاث علامات في خط واحد.',
      'ثلاث قطع فقط لكل لاعب: عندما تضع الرابعة تختفي أقدم قطعة لك (تنبض قبل أن تختفي). لا تعادل!',
      'إكس أو الكبيرة: 9 لوحات صغيرة. المربع الذي تلعب فيه يحدد اللوحة التي يلعب فيها خصمك. اربح ثلاث لوحات في خط.',
    ],
    play: (level, bots) => XoGame(level: level, bots: bots),
    online: (room) => XoGame(room: room),
  ),
];
