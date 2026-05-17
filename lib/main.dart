import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DrinkRecord {
  final int amount;
  final DateTime time;
  DrinkRecord({required this.amount, required this.time});
  Map<String, dynamic> toJson() => {'amount': amount, 'time': time.toIso8601String()};
  factory DrinkRecord.fromJson(Map<String, dynamic> json) =>
      DrinkRecord(amount: json['amount'], time: DateTime.parse(json['time']));
}

class DrinkStorage {
  static const _recordsKey = 'drink_records';
  static const _goalKey = 'daily_goal';
  static const _dateKey = 'record_date';

  static Future<List<DrinkRecord>> loadToday() async {
    final prefs = await SharedPreferences.getInstance();
    final dateStr = prefs.getString(_dateKey);
    final today = DateTime.now();
    final todayStr = '${today.year}-${today.month}-${today.day}';
    if (dateStr != todayStr) {
      await prefs.setString(_dateKey, todayStr);
      await prefs.setStringList(_recordsKey, []);
      return [];
    }
    final data = prefs.getStringList(_recordsKey) ?? [];
    return data.map((s) => DrinkRecord.fromJson(json.decode(s))).toList();
  }

  static Future<void> addRecord(int amount) async {
    final records = await loadToday();
    records.add(DrinkRecord(amount: amount, time: DateTime.now()));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_recordsKey, records.map((r) => json.encode(r.toJson())).toList());
  }

  static Future<void> removeLast() async {
    final records = await loadToday();
    if (records.isNotEmpty) records.removeLast();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_recordsKey, records.map((r) => json.encode(r.toJson())).toList());
  }

  static Future<int> loadGoal() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_goalKey) ?? 2000;
  }

  static Future<void> saveGoal(int goal) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_goalKey, goal);
  }

  static Future<List<int>> loadWeekHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final week = prefs.getStringList('week_history') ?? [];
    return week.map((s) => int.tryParse(s) ?? 0).toList();
  }

  static Future<void> saveDayTotal(int total) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final todayStr = '${now.year}-${now.month}-${now.day}';
    // Store last 7 days
    final history = await loadWeekHistory();
    final dates = prefs.getStringList('week_dates') ?? [];
    final idx = dates.indexOf(todayStr);
    if (idx >= 0) {
      history[idx] = total;
    } else {
      history.add(total);
      dates.add(todayStr);
      if (history.length > 7) { history.removeAt(0); dates.removeAt(0); }
    }
    await prefs.setStringList('week_history', history.map((v) => v.toString()).toList());
    await prefs.setStringList('week_dates', dates.map((d) => d.toString()).toList());
  }
}

void main() => runApp(const WaterApp());

class WaterApp extends StatelessWidget {
  const WaterApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '喝水提醒', debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF03A9F4), brightness: Brightness.light, useMaterial3: true),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  List<DrinkRecord> _records = [];
  int _dailyGoal = 2000;
  int _weekTotal = 0;
  List<int> _weekHistory = [];
  late AnimationController _waveController;
  late Animation<double> _waveAnimation;

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(vsync: this, duration: const Duration(seconds: 2));
    _waveAnimation = Tween<double>(begin: 0, end: 1).animate(CurvedAnimation(parent: _waveController, curve: Curves.easeInOut));
    _waveController.repeat(reverse: true);
    _load();
  }

  @override
  void dispose() {
    _waveController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final records = await DrinkStorage.loadToday();
    final goal = await DrinkStorage.loadGoal();
    final week = await DrinkStorage.loadWeekHistory();
    final total = records.fold<int>(0, (s, r) => s + r.amount);
    final wkTotal = week.fold<int>(0, (s, v) => s + v);
    if (mounted) setState(() {
      _records = records;
      _dailyGoal = goal;
      _weekHistory = week;
      _weekTotal = wkTotal;
    });
    await DrinkStorage.saveDayTotal(total);
  }

  int get _total => _records.fold<int>(0, (s, r) => s + r.amount);
  double get _progress => (_total / _dailyGoal).clamp(0.0, 1.0);

  Future<void> _addDrink(int amount) async {
    await DrinkStorage.addRecord(amount);
    _load();
  }

  Future<void> _undoDrink() async {
    await DrinkStorage.removeLast();
    _load();
  }

  Future<void> _editGoal() async {
    final controller = TextEditingController(text: _dailyGoal.toString());
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('每日目标'),
        content: TextField(controller: controller, keyboardType: TextInputType.number, decoration: const InputDecoration(suffixText: 'ml')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, int.tryParse(controller.text)), child: const Text('确定')),
        ],
      ),
    );
    if (result != null && result > 0) {
      await DrinkStorage.saveGoal(result);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final cups = (_total / 250).floor();
    final remaining = _dailyGoal - _total;
    return Scaffold(
      appBar: AppBar(
        title: const Text('喝水提醒'),
        actions: [IconButton(icon: const Icon(Icons.settings), onPressed: _editGoal)],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            // Water level display
            GestureDetector(
              onTap: _editGoal,
              child: SizedBox(
                height: 220,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AnimatedBuilder(
                      animation: _waveAnimation,
                      builder: (_, child) => CustomPaint(
                        size: const Size(160, 160),
                        painter: _WaterPainter(progress: _progress, waveOffset: _waveAnimation.value, color: color),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$_total', style: TextStyle(fontSize: 42, fontWeight: FontWeight.bold, color: _progress > 0.5 ? Colors.white : Colors.black87)),
                        Text('/ $_dailyGoal ml', style: TextStyle(fontSize: 16, color: _progress > 0.5 ? Colors.white70 : Colors.grey)),
                        const SizedBox(height: 4),
                        Text('约 $cups 杯水', style: TextStyle(fontSize: 14, color: _progress > 0.5 ? Colors.white70 : Colors.grey)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (remaining > 0)
              Text('还需喝 ${remaining}ml', style: TextStyle(fontSize: 16, color: color, fontWeight: FontWeight.w500))
            else
              Text('🎉 今日达标！', style: TextStyle(fontSize: 18, color: Colors.green[600], fontWeight: FontWeight.bold)),
            const SizedBox(height: 20),
            // Quick add buttons
            Wrap(
              spacing: 12, runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                _DrinkButton(amount: 150, icon: Icons.local_drink, label: '150ml', onTap: () => _addDrink(150)),
                _DrinkButton(amount: 250, icon: Icons.local_cafe, label: '250ml', onTap: () => _addDrink(250)),
                _DrinkButton(amount: 350, icon: Icons.water_drop, label: '350ml', onTap: () => _addDrink(350)),
                _DrinkButton(amount: 500, icon: Icons.water, label: '500ml', onTap: () => _addDrink(500)),
              ],
            ),
            const SizedBox(height: 12),
            // Custom amount
            OutlinedButton.icon(
              onPressed: () async {
                final ctrl = TextEditingController();
                final result = await showDialog<int>(context: context, builder: (ctx) => AlertDialog(
                  title: const Text('自定义水量'), content: TextField(controller: ctrl, keyboardType: TextInputType.number, decoration: const InputDecoration(suffixText: 'ml')),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
                    TextButton(onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)), child: const Text('确定')),
                  ],
                ));
                if (result != null && result > 0) _addDrink(result);
              },
              icon: const Icon(Icons.edit), label: const Text('自定义'),
            ),
            const SizedBox(height: 20),
            // Undo
            if (_records.isNotEmpty)
              TextButton.icon(onPressed: _undoDrink, icon: const Icon(Icons.undo), label: const Text('撤销上一次')),
            // Week summary
            const SizedBox(height: 24),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('本周统计', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    if (_weekHistory.isNotEmpty)
                      SizedBox(
                        height: 100,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: _weekHistory.asMap().entries.map((e) {
                            final dayLabels = ['一', '二', '三', '四', '五', '六', '日'];
                            final idx = e.key + (DateTime.now().weekday - _weekHistory.length);
                            final pct = e.value / _dailyGoal;
                            return Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Text('${e.value}ml', style: TextStyle(fontSize: 10, color: e.value >= _dailyGoal ? Colors.green : Colors.grey)),
                                    const SizedBox(height: 4),
                                    Container(
                                      height: 60 * (pct.clamp(0.05, 1.0)),
                                      decoration: BoxDecoration(
                                        color: e.value >= _dailyGoal ? Colors.green : color.withValues(alpha: 0.5),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(dayLabels[((idx - 1) % 7 + 7) % 7], style: const TextStyle(fontSize: 10, color: Colors.grey)),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    const Divider(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('周均饮水'),
                        Text('${_weekHistory.isEmpty ? 0 : (_weekTotal ~/ _weekHistory.length)}ml / 天', style: const TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DrinkButton extends StatelessWidget {
  final int amount;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _DrinkButton({required this.amount, required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 72, height: 72,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary, size: 28),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.primary)),
          ],
        ),
      ),
    );
  }
}

class _WaterPainter extends CustomPainter {
  final double progress;
  final double waveOffset;
  final Color color;

  _WaterPainter({required this.progress, required this.waveOffset, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // Background circle
    final bgPaint = Paint()..color = Colors.grey[200]!;
    canvas.drawCircle(center, radius, bgPaint);

    // Water fill
    final waterHeight = progress * size.height;
    final topY = size.height - waterHeight;

    final waterPath = Path();
    waterPath.moveTo(0, size.height);
    waterPath.lineTo(0, topY);
    for (double x = 0; x <= size.width; x++) {
      final y = topY + 4 * (1 - progress) * (waveOffset < 0.5 ? waveOffset : 1 - waveOffset) * 2;
      waterPath.lineTo(x, y);
    }
    waterPath.lineTo(size.width, size.height);
    waterPath.close();

    // Clip to circle
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: center, radius: radius)));
    canvas.drawPath(waterPath, Paint()..color = color.withValues(alpha: 0.6));
    canvas.restore();

    // Border
    canvas.drawCircle(center, radius, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(covariant _WaterPainter old) => old.progress != progress || old.waveOffset != waveOffset;
}

