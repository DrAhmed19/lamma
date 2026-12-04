import 'dart:math' as math;

import 'connect4_bot.dart';
import 'connect4_logic.dart';
import 'domino_bot.dart';
import 'draw_logic.dart';
import 'domino_logic.dart';
import 'game_model.dart';
import 'hazura_logic.dart';
import 'hockey_bot.dart';
import 'hockey_logic.dart';
import 'math_logic.dart';
import 'memory_logic.dart';
import 'muhaibes_bot.dart';
import 'muhaibes_logic.dart';
import 'pigeon_bot.dart';
import 'pigeon_logic.dart';
import 'quiz_logic.dart';
import 'reaction_logic.dart';
import 'ship_logic.dart';
import 'soccer_bot.dart';
import 'soccer_logic.dart';
import 'spy_logic.dart';
import 'tug_logic.dart';
import 'whois_logic.dart';
import 'xo_bot.dart';
import 'xo_logic.dart';

/// كل الألعاب اللي قواعدها صارت على الأساس المشترك (تشتغل أونلاين)
const onlineGames = {'xo', 'connect4', 'tug', 'pigeon', 'hockey', 'reaction', 'quiz', 'muhaibes', 'domino', 'whois', 'spy', 'hazura', 'draw', 'soccer', 'memory', 'math', 'ship'};

/// ألعاب يلعبها الكمبيوتر (بالغرف وعلى الجهاز)
const botGames = {'domino', 'xo', 'connect4', 'quiz', 'reaction', 'tug', 'hockey', 'pigeon', 'muhaibes', 'soccer', 'memory', 'math', 'ship'};

/// ألعاب بيها مستويات (سهل/متوسط/صعب) بدل عادي/مجنون
const levelGames = {'domino', 'xo', 'connect4', 'quiz', 'reaction', 'tug', 'hockey', 'pigeon', 'muhaibes', 'whois', 'spy', 'hazura', 'draw', 'soccer', 'memory', 'math', 'ship'};

/// حركة الكمبيوتر بلعبة [m] للاعب [player] بمستوى [level] (0-2). null = ماكو شي يسويه هسة.
/// [peek] = بس نسأل "عنده شي يسويه؟" بدون ما يحسب الحركة (رخيص، كل إطار).
Map<String, dynamic>? botMove(GameModel m, int player, int level, math.Random r, {bool peek = false}) {
  if (m is DominoModel) {
    if (m.over) return null;
    if (m.phase == 'round') return m.nextOk[player] ? null : {'a': 'next'};
    // درجات العقل الداخلية (0-4): الوحش (4) كان للصعب وما ينغلب، هسة الصعب = 3
    return DominoBot.move(m, player, const [1, 2, 3][level.clamp(0, 2)], r);
  }
  if (m is QuizModel) {
    if (!m.started || m.reveal || m.over || m.answers[player] >= 0 || m.out[player]) return null;
    // مثل الإنسان: لكل سؤال يا يعرف الجواب (يجاوب بسرعة وصح) يا ما يعرفه (يتردد وبعدين يحزر).
    // فمرات يسبقني ومرات أسبقه. كل شي ثابت للسؤال (hash) حتى ما يتغير كل إطار.
    final lv = level.clamp(0, 2);
    int h(int k) => ((m.qi + 1) * 7919 + player * 104729 + k * 1299709 + m.current.$1.length * 131) & 0x7fffffff;
    double u(int k) => (h(k) % 10000) / 10000;
    final knows = u(1) < const [0.45, 0.6, 0.75][lv];
    final wait = knows
        ? const [3.5, 2.8, 2.0][lv] + u(2) * const [4.0, 3.5, 3.0][lv]
        : const [6.0, 5.5, 5.0][lv] + u(2) * 4.0;
    if (m.time - m.askedAt < wait) return null;
    if (peek) return const {};
    final c = m.current.$3;
    // ما يعرفه: يحزر (ربع الأحيان يطلع صح)
    final a = knows ? c : (u(3) < 0.25 ? c : (c + 1 + (h(4) % 3)) % 4);
    return {'m': 'ans', 'a': a};
  }
  if (m is ReactionModel) {
    if (!m.started || m.over || m.out[player] || m.fouled[player]) return null;
    final lv = level.clamp(0, 2);
    final key = (m.nextAt * 1000).round() + player * 13 + m.score[0] * 7;
    if (m.rs == ReactionModel.go) {
      // الإنسان بالتلفون يضغط بعد 0.35-0.45 ثانية: السهل أبطأ بوضوح، الصعب قريب من السريع
      final due = const [0.70, 0.48, 0.36][lv] + (key % 20) / 100 * const [1.25, 1.0, 0.75][lv];
      if (m.time - m.goAt < due) return null;
    } else if (m.rs == ReactionModel.decoy) {
      // الضعيف يقع بالخدعة أحياناً
      final falls = (key % 100) < const [35, 15, 5][lv];
      if (!falls || m.time < m.decoyEnd - 0.3) return null;
    } else {
      return null;
    }
    return const {'m': 'tap', 'w': 0};
  }
  if (m is MuhaibesModel) return MuhaibesBot.move(m, player, level, r);
  if (m is PigeonModel) return PigeonBot.move(m, player, level, r, peek: peek);
  if (m is HockeyModel) {
    if (peek) return !m.over && !m.counting ? const {'w': 0} : null;
    return HockeyBot.move(m, player, level, r);
  }
  if (m is ShipModel) return ShipBot.move(m, player, level, peek: peek);
  if (m is MathModel) return MathBot.move(m, player, level, peek: peek);
  if (m is MemoryModel) {
    if (peek) return !m.over && m.phase == 'play' && m.turn == player ? const {} : null;
    return MemoryBot.move(m, player, level);
  }
  if (m is SoccerModel) {
    if (peek) return !m.over && !m.counting ? const {'w': 0} : null;
    return SoccerBot.move(m, player, level, r);
  }
  if (m is TugModel) {
    if (m.over || m.counting) return null;
    // ضغطات بالثانية (الإنسان العادي 6-7)
    final rate = const [4.0, 5.5, 7.0][level.clamp(0, 2)];
    final want = (rate * (m.time - m.startAt) * (0.9 + 0.2 * ((m.time * 3).floor() % 2))).floor();
    if (m.stopping) return null;
    if (m.taps[player] >= want) return null;
    return const {'m': 'tap', 'w': 0};
  }
  if (m is Connect4Model) {
    if (peek) return !m.over && m.turn == player ? const {} : null;
    return Connect4Bot.move(m, player, r);
  }
  if (m is XoModel) {
    if (peek) return !m.over && m.turn == player ? const {} : null;
    return XoBot.move(m, player, r);
  }
  return null;
}

GameModel createModel(String id, {required int players, required bool crazy, required int seed, int level = -1}) {
  switch (id) {
    case 'xo':
      return XoModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 0 : level);
    case 'connect4':
      return Connect4Model(players: players, crazy: crazy, seed: seed, level: level < 0 ? 0 : level);
    case 'tug':
      return TugModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 0 : level);
    case 'pigeon':
      return PigeonModel(players: players, crazy: level >= 0 ? level >= 1 : crazy, seed: seed, level: level);
    case 'hockey':
      return HockeyModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 0 : level);
    case 'reaction':
      return ReactionModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 1 : level);
    case 'quiz':
      return QuizModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 1 : level);
    case 'muhaibes':
      return MuhaibesModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 1 : level);
    case 'domino':
      return DominoModel(players: players, crazy: crazy, seed: seed, level: level);
    case 'whois':
      return WhoisModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 1 : level);
    case 'spy':
      return SpyModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 1 : level);
    case 'ship':
      return ShipModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 1 : level);
    case 'math':
      return MathModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 0 : level);
    case 'memory':
      return MemoryModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 0 : level);
    case 'soccer':
      return SoccerModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 0 : level);
    case 'draw':
      return DrawModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 1 : level);
    case 'hazura':
      return HazuraModel(players: players, crazy: crazy, seed: seed, level: level < 0 ? 1 : level);
  }
  throw ArgumentError('unknown game $id');
}

GameModel restoreModel(Map<String, dynamic> j) {
  switch (j['id']) {
    case 'xo':
      return XoModel.restore(j);
    case 'connect4':
      return Connect4Model.restore(j);
    case 'tug':
      return TugModel.restore(j);
    case 'pigeon':
      return PigeonModel.restore(j);
    case 'hockey':
      return HockeyModel.restore(j);
    case 'reaction':
      return ReactionModel.restore(j);
    case 'quiz':
      return QuizModel.restore(j);
    case 'muhaibes':
      return MuhaibesModel.restore(j);
    case 'domino':
      return DominoModel.restore(j);
    case 'whois':
      return WhoisModel.restore(j);
    case 'spy':
      return SpyModel.restore(j);
    case 'hazura':
      return HazuraModel.restore(j);
    case 'draw':
      return DrawModel.restore(j);
    case 'soccer':
      return SoccerModel.restore(j);
    case 'memory':
      return MemoryModel.restore(j);
    case 'math':
      return MathModel.restore(j);
    case 'ship':
      return ShipModel.restore(j);
  }
  throw ArgumentError('unknown game ${j['id']}');
}
