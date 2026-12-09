import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HPP Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: const Color(0xFF1E40AF)),
      home: const Shell(),
    );
  }
}

String rp(num v) {
  final n = v.round();
  final d = n.abs().toString();
  final b = StringBuffer();
  for (int i = 0; i < d.length; i++) {
    b.write(d[i]);
    if (d.length - i > 1 && (d.length - i) % 3 == 1) b.write('.');
  }
  return '${n < 0 ? '-' : ''}Rp $b';
}

class Bahan {
  String nama;
  int biaya;
  Bahan(this.nama, this.biaya);
  Map<String, dynamic> toJson() => {'n': nama, 'b': biaya};
  factory Bahan.fromJson(Map<String, dynamic> j) => Bahan(j['n'], j['b']);
}

class Produk {
  String id, nama;
  List<Bahan> bahan;
  int ops, fixed, qty;
  double admin, margin;
  Produk({
    required this.id,
    required this.nama,
    required this.bahan,
    required this.ops,
    required this.fixed,
    required this.qty,
    required this.admin,
    required this.margin,
  });

  int get totalBahan => bahan.fold(0, (s, e) => s + e.biaya);
  int get totalModal => totalBahan + ops;
  double get hpp => qty > 0 ? totalModal / qty : 0;
  double get hargaJual => hpp <= 0 ? 0 : (hpp * (1 + margin / 100)) / (1 - admin.clamp(0, 90) / 100);
  double get labaUnit => hargaJual * (1 - admin.clamp(0, 90) / 100) - hpp;
  int get bep => (fixed > 0 && labaUnit > 0) ? (fixed / labaUnit).ceil() : 0;

  Map<String, dynamic> toJson() => {
    'id': id, 'nama': nama, 'ops': ops, 'fixed': fixed, 'qty': qty,
    'admin': admin, 'margin': margin, 'bahan': bahan.map((e) => e.toJson()).toList(),
  };

  factory Produk.fromJson(Map<String, dynamic> j) => Produk(
    id: j['id'], nama: j['nama'], ops: j['ops'], fixed: j['fixed'] ?? 0,
    qty: j['qty'], admin: (j['admin'] as num).toDouble(), margin: (j['margin'] as num).toDouble(),
    bahan: (j['bahan'] as List).map((e) => Bahan.fromJson(e)).toList(),
  );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  List<Produk> _list = [];
  Produk? _edit;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('hpp_v2');
    if (raw != null) {
      setState(() => _list = (jsonDecode(raw) as List).map((e) => Produk.fromJson(e)).toList());
    }
  }

  Future<void> _saveAll() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('hpp_v2', jsonEncode(_list.map((e) => e.toJson()).toList()));
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      CalcPage(
        key: ValueKey(_edit?.id ?? 'new'),
        init: _edit,
        onSave: (item) async {
          final i = _list.indexWhere((e) => e.id == item.id);
          setState(() {
            if (i >= 0) _list[i] = item; else _list.insert(0, item);
            _edit = null;
          });
          await _saveAll();
        },
      ),
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SizedBox(height: 24),
          Text('Katalog HPP Tersimpan', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          if (_list.isEmpty) const Text('Belum ada produk tersimpan.'),
          ..._list.map((p) => Card(
            child: ListTile(
              onTap: () => setState(() { _edit = p; _tab = 0; }),
              title: Text(p.nama, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('HPP: ${rp(p.hpp)} | Jual: ${rp(p.hargaJual)} (${p.margin}%)'),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  setState(() => _list.removeWhere((e) => e.id == p.id));
                  await _saveAll();
                },
              ),
            ),
          )),
        ],
      ),
      const MarketPage(),
    ];

    return Scaffold(
      body: pages[_tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.calculate), label: 'Kalkulator'),
          NavigationDestination(icon: Icon(Icons.inventory_2), label: 'Katalog'),
          NavigationDestination(icon: Icon(Icons.trending_up), label: 'Kurs & Beras'),
        ],
      ),
    );
  }
}

class CalcPage extends StatefulWidget {
  final Produk? init;
  final Future<void> Function(Produk) onSave;
  const CalcPage({super.key, this.init, required this.onSave});
  @override
  State<CalcPage> createState() => _CalcPageState();
}

class _CalcPageState extends State<CalcPage> {
  final _nama = TextEditingController();
  final _ops = TextEditingController(text: '0');
  final _fixed = TextEditingController(text: '0');
  final _qty = TextEditingController(text: '1');
  final _admin = TextEditingController(text: '0');
  final _margin = TextEditingController(text: '30');
  late List<Bahan> _bahan;

  @override
  void initState() {
    super.initState();
    final p = widget.init;
    if (p != null) {
      _nama.text = p.nama; _ops.text = '${p.ops}'; _fixed.text = '${p.fixed}';
      _qty.text = '${p.qty}'; _admin.text = '${p.admin}'; _margin.text = '${p.margin}';
      _bahan = p.bahan.map((e) => Bahan(e.nama, e.biaya)).toList();
    } else {
      _bahan = [Bahan('Bahan Utama', 0)];
    }
  }

  Produk _current() => Produk(
    id: widget.init?.id ?? '${DateTime.now().millisecondsSinceEpoch}',
    nama: _nama.text.trim().isEmpty ? 'Produk Baru' : _nama.text.trim(),
    bahan: _bahan,
    ops: int.tryParse(_ops.text) ?? 0,
    fixed: int.tryParse(_fixed.text) ?? 0,
    qty: (int.tryParse(_qty.text) ?? 1).clamp(1, 999999),
    admin: double.tryParse(_admin.text.replaceAll(',', '.')) ?? 0,
    margin: double.tryParse(_margin.text.replaceAll(',', '.')) ?? 0,
  );

  Future<void> _editBahan([int? idx]) async {
    final n = TextEditingController(text: idx != null ? _bahan[idx].nama : '');
    final b = TextEditingController(text: idx != null && _bahan[idx].biaya > 0 ? '${_bahan[idx].biaya}' : '');
    final res = await showDialog<Bahan>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(idx == null ? 'Tambah Bahan' : 'Edit Bahan'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: n, decoration: const InputDecoration(labelText: 'Nama Bahan', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: b, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'Biaya (Rp)', border: OutlineInputBorder())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          FilledButton(onPressed: () { if (n.text.trim().isNotEmpty) Navigator.pop(c, Bahan(n.text.trim(), int.tryParse(b.text) ?? 0)); }, child: const Text('Simpan')),
        ],
      ),
    );
    if (res != null) setState(() { if (idx == null) _bahan.add(res); else _bahan[idx] = res; });
  }

  @override
  Widget build(BuildContext context) {
    final p = _current();
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kalkulator HPP Pro'),
        actions: [
          IconButton(
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: '*HPP ${p.nama}*\nModal: ${rp(p.totalModal)} (${p.qty} unit)\nHPP/unit: ${rp(p.hpp)}\nHarga Jual: ${rp(p.hargaJual)}\nLaba/unit: ${rp(p.labaUnit)}'));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ringkasan disalin')));
            },
          ),
          IconButton(
            icon: const Icon(Icons.save),
            onPressed: () async {
              await widget.onSave(p);
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tersimpan di Katalog')));
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: cs.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Harga Jual Rekomendasi / Unit', style: TextStyle(color: cs.onPrimaryContainer)),
                Text(rp(p.hargaJual), style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold, color: cs.onPrimaryContainer)),
                const SizedBox(height: 8),
                Text('HPP/unit: ${rp(p.hpp)}  |  Laba/unit: ${rp(p.labaUnit)}', style: TextStyle(color: cs.onPrimaryContainer)),
                Text('Total Profit Batch: ${rp(p.labaUnit * p.qty)}${p.bep > 0 ? '  |  BEP: ${p.bep} unit' : ''}', style: TextStyle(color: cs.onPrimaryContainer)),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          TextField(controller: _nama, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Nama Produk', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('Bahan Baku (${rp(p.totalBahan)})', style: Theme.of(context).textTheme.titleMedium),
            TextButton.icon(onPressed: () => _editBahan(), icon: const Icon(Icons.add), label: const Text('Tambah')),
          ]),
          ..._bahan.asMap().entries.map((e) => Card(
            child: ListTile(
              onTap: () => _editBahan(e.key),
              title: Text(e.value.nama),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(rp(e.value.biaya), style: const TextStyle(fontWeight: FontWeight.w600)),
                if (_bahan.length > 1) IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _bahan.removeAt(e.key))),
              ]),
            ),
          )),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: _ops, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Kemasan & Ops (Rp)', border: OutlineInputBorder()))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _qty, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah Unit', border: OutlineInputBorder()))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: _margin, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Margin (%)', border: OutlineInputBorder()))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _admin, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Admin/Pajak (%)', border: OutlineInputBorder()))),
          ]),
          const SizedBox(height: 10),
          TextField(controller: _fixed, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Biaya Tetap (Opsional untuk BEP)', border: OutlineInputBorder())),
        ],
      ),
    );
  }
}

class MarketPage extends StatefulWidget {
  const MarketPage({super.key});
  @override
  State<MarketPage> createState() => _MarketPageState();
}

class _MarketPageState extends State<MarketPage> {
  bool _loading = true;
  String? _err;
  Map<String, double> _rates = {};
  List> _news = [];
  final _amt = TextEditingController(text: '1');
  String _cur = 'USD';
  static const _curs = ['USD', 'SGD', 'MYR', 'EUR', 'JPY', 'SAR', 'AUD', 'CNY'];

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() { _loading = true; _err = null; });
    try {
      final res = await Future.wait([
        http.get(Uri.parse('https://open.er-api.com/v6/latest/USD')),
        http.get(Uri.parse('https://news.google.com/rss/search?q=harga+beras+terbaru+indonesia&hl=id&gl=ID&ceid=ID:id')),
      ]);
      if (res[0].statusCode == 200) {
        final r = jsonDecode(res[0].body)['rates'] as Map<String, dynamic>;
        final idr = (r['IDR'] as num).toDouble();
        _rates = {for (final c in _curs) if (r[c] != null) c: idr / (r[c] as num).toDouble()};
      }
      if (res[1].statusCode == 200) {
        final xml = res[1].body;
        String clean(String s) => s.replaceAll('<![CDATA[', '').replaceAll(']]>', '').replaceAll('&amp;', '&').replaceAll('&quot;', '"').trim();
        _news = RegExp(r'<item>(.*?)</item>', dotAll: true).allMatches(xml).take(12).map((m) {
          final b = m.group(1) ?? '';
          return {
            't': clean(RegExp(r'<title>(.*?)</title>', dotAll: true).firstMatch(b)?.group(1) ?? ''),
            'l': clean(RegExp(r'<link>(.*?)</link>', dotAll: true).firstMatch(b)?.group(1) ?? ''),
            'd': clean(RegExp(r'<pubDate>(.*?)</pubDate>', dotAll: true).firstMatch(b)?.group(1) ?? ''),
          };
        }).where((e) => e['t']!.isNotEmpty).toList();
      }
    } catch (_) {
      _err = 'Gagal memuat data. Cek internet HP.';
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final val = (double.tryParse(_amt.text.replaceAll(',', '.')) ?? 0) * (_rates[_cur] ?? 0);
    return Scaffold(
      appBar: AppBar(title: const Text('Kurs IDR & Berita Beras'), actions: [IconButton(onPressed: _fetch, icon: const Icon(Icons.refresh))]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _err != null
              ? Center(child: FilledButton(onPressed: _fetch, child: Text('$_err (Coba Lagi)')))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text('Kurs Rupiah Live', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Expanded(child: TextField(controller: _amt, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah', border: OutlineInputBorder()))),
                            const SizedBox(width: 10),
                            DropdownButton<String>(value: _cur, items: _curs.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(), onChanged: (v) => setState(() => _cur = v!)),
                          ]),
                          const SizedBox(height: 8),
                          Text('Setara: ${rp(val)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, children: _rates.entries.map((e) => Chip(label: Text('1 ${e.key} = ${rp(e.value)}'))).toList()),
                    const SizedBox(height: 16),
                    Text('Berita Harga Beras Terbaru', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    ..._news.map((n) => Card(
                      child: ListTile(
                        onTap: () => launchUrl(Uri.parse(n['l']!), mode: LaunchMode.externalApplication),
                        title: Text(n['t']!, maxLines: 3, overflow: TextOverflow.ellipsis),
                        subtitle: Text(n['d']!, maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: const Icon(Icons.open_in_new, size: 18),
                      ),
                    )),
                  ],
                ),
    );
  }
}

