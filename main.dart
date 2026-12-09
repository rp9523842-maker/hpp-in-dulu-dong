import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  runApp(const HppProApp());
}

class HppProApp extends StatelessWidget {
  const HppProApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HPP Pro & Pasar',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF1E40AF),
        brightness: Brightness.light,
      ),
      home: const MainShell(),
    );
  }
}

String formatRupiah(num amount) {
  final rounded = amount.round();
  final isNeg = rounded < 0;
  final digits = rounded.abs().toString();
  final buf = StringBuffer();
  for (int i = 0; i < digits.length; i++) {
    final fromRight = digits.length - i;
    buf.write(digits[i]);
    if (fromRight > 1 && fromRight % 3 == 1) {
      buf.write('.');
    }
  }
  return '${isNeg ? '-' : ''}Rp ${buf.toString()}';
}

class MaterialItem {
  String name;
  int cost;

  MaterialItem({required this.name, required this.cost});

  Map<String, dynamic> toJson() => {'name': name, 'cost': cost};

  factory MaterialItem.fromJson(Map<String, dynamic> json) => MaterialItem(
        name: json['name'] as String,
        cost: json['cost'] as int,
      );
}

class HppProduct {
  final String id;
  final String name;
  final List<MaterialItem> materials;
  final int packagingAndOpsCost;
  final int fixedCost;
  final int batchQty;
  final double adminPct;
  final double marginPct;
  final DateTime updatedAt;

  HppProduct({
    required this.id,
    required this.name,
    required this.materials,
    required this.packagingAndOpsCost,
    required this.fixedCost,
    required this.batchQty,
    required this.adminPct,
    required this.marginPct,
    required this.updatedAt,
  });

  int get totalMaterialCost =>
      materials.fold(0, (sum, item) => sum + item.cost);

  int get totalBatchCost => totalMaterialCost + packagingAndOpsCost;

  double get hppPerUnit => batchQty > 0 ? totalBatchCost / batchQty : 0;

  double get recommendedPrice {
    if (hppPerUnit <= 0) return 0;
    final safeAdmin = adminPct.clamp(0.0, 90.0);
    final baseWithMargin = hppPerUnit * (1 + (marginPct / 100));
    return baseWithMargin / (1 - (safeAdmin / 100));
  }

  double get adminFeePerUnit =>
      recommendedPrice * (adminPct.clamp(0.0, 90.0) / 100);

  double get netProfitPerUnit =>
      recommendedPrice - adminFeePerUnit - hppPerUnit;

  double get totalBatchProfit => netProfitPerUnit * batchQty;

  int get bepUnits {
    if (fixedCost <= 0 || netProfitPerUnit <= 0) return 0;
    return (fixedCost / netProfitPerUnit).ceil();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'materials': materials.map((e) => e.toJson()).toList(),
        'packagingAndOpsCost': packagingAndOpsCost,
        'fixedCost': fixedCost,
        'batchQty': batchQty,
        'adminPct': adminPct,
        'marginPct': marginPct,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory HppProduct.fromJson(Map<String, dynamic> json) => HppProduct(
        id: json['id'] as String,
        name: json['name'] as String,
        materials: (json['materials'] as List<dynamic>)
            .map((e) => MaterialItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        packagingAndOpsCost: json['packagingAndOpsCost'] as int,
        fixedCost: (json['fixedCost'] as int?) ?? 0,
        batchQty: json['batchQty'] as int,
        adminPct: (json['adminPct'] as num).toDouble(),
        marginPct: (json['marginPct'] as num).toDouble(),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  static const _storageKey = 'hpp_pro_products_v1';
  int _tabIndex = 0;
  List<HppProduct> _savedProducts = [];
  HppProduct? _editingProduct;

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  Future<void> _loadProducts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      final list = jsonDecode(raw) as List<dynamic>;
      _savedProducts = list
          .map((e) => HppProduct.fromJson(e as Map<String, dynamic>))
          .toList();
      if (mounted) setState(() {});
    }
  }

  Future<void> _saveProducts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonEncode(_savedProducts.map((e) => e.toJson()).toList());
    await prefs.setString(_storageKey, raw);
  }

  Future<void> _upsertProduct(HppProduct product) async {
    final idx = _savedProducts.indexWhere((p) => p.id == product.id);
    setState(() {
      if (idx >= 0) {
        _savedProducts[idx] = product;
      } else {
        _savedProducts.insert(0, product);
      }
      _editingProduct = null;
    });
    await _saveProducts();
  }

  Future<void> _deleteProduct(String id) async {
    setState(() {
      _savedProducts.removeWhere((p) => p.id == id);
    });
    await _saveProducts();
  }

  void _loadIntoCalculator(HppProduct product) {
    setState(() {
      _editingProduct = product;
      _tabIndex = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      CalculatorPage(
        key: ValueKey(_editingProduct?.id ?? 'new'),
        initialProduct: _editingProduct,
        onSave: _upsertProduct,
      ),
      CatalogPage(
        products: _savedProducts,
        onSelect: _loadIntoCalculator,
        onDelete: _deleteProduct,
      ),
      const MarketInfoPage(),
    ];

    return Scaffold(
      body: pages[_tabIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.calculate_outlined),
            selectedIcon: Icon(Icons.calculate),
            label: 'Kalkulator',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Katalog',
          ),
          NavigationDestination(
            icon: Icon(Icons.trending_up_outlined),
            selectedIcon: Icon(Icons.trending_up),
            label: 'Kurs & Beras',
          ),
        ],
      ),
    );
  }
}

class CalculatorPage extends StatefulWidget {
  final HppProduct? initialProduct;
  final Future<void> Function(HppProduct) onSave;

  const CalculatorPage({
    super.key,
    required this.initialProduct,
    required this.onSave,
  });

  @override
  State<CalculatorPage> createState() => _CalculatorPageState();
}

class _CalculatorPageState extends State<CalculatorPage> {
  final _nameCtrl = TextEditingController();
  final _opsCtrl = TextEditingController(text: '0');
  final _fixedCtrl = TextEditingController(text: '0');
  final _qtyCtrl = TextEditingController(text: '1');
  final _adminCtrl = TextEditingController(text: '0');
  final _marginCtrl = TextEditingController(text: '30');

  late List<MaterialItem> _materials;

  @override
  void initState() {
    super.initState();
    final p = widget.initialProduct;
    if (p != null) {
      _nameCtrl.text = p.name;
      _opsCtrl.text = p.packagingAndOpsCost.toString();
      _fixedCtrl.text = p.fixedCost.toString();
      _qtyCtrl.text = p.batchQty.toString();
      _adminCtrl.text = p.adminPct.toString();
      _marginCtrl.text = p.marginPct.toString();
      _materials = p.materials
          .map((m) => MaterialItem(name: m.name, cost: m.cost))
          .toList();
    } else {
      _materials = [
        MaterialItem(name: 'Bahan Utama', cost: 0),
      ];
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _opsCtrl.dispose();
    _fixedCtrl.dispose();
    _qtyCtrl.dispose();
    _adminCtrl.dispose();
    _marginCtrl.dispose();
    super.dispose();
  }

  HppProduct _buildCurrentProduct() {
    return HppProduct(
      id: widget.initialProduct?.id ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameCtrl.text.trim().isEmpty
          ? 'Produk Tanpa Nama'
          : _nameCtrl.text.trim(),
      materials: _materials,
      packagingAndOpsCost: int.tryParse(_opsCtrl.text.trim()) ?? 0,
      fixedCost: int.tryParse(_fixedCtrl.text.trim()) ?? 0,
      batchQty: (int.tryParse(_qtyCtrl.text.trim()) ?? 1).clamp(1, 1000000),
      adminPct: double.tryParse(_adminCtrl.text.replaceAll(',', '.')) ?? 0,
      marginPct: double.tryParse(_marginCtrl.text.replaceAll(',', '.')) ?? 0,
      updatedAt: DateTime.now(),
    );
  }

  Future<void> _addOrEditMaterial([int? index]) async {
    final isEdit = index != null;
    final nameCtrl = TextEditingController(
      text: isEdit ? _materials[index].name : '',
    );
    final costCtrl = TextEditingController(
      text: isEdit && _materials[index].cost > 0
          ? _materials[index].cost.toString()
          : '',
    );

    final result = await showDialog<MaterialItem>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEdit ? 'Edit Bahan' : 'Tambah Bahan Baku'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nama Bahan',
                hintText: 'Misal: Beras 5kg, Gula, Cup',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: costCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Biaya (Rp)',
                hintText: 'Misal: 75000',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () {
              final n = nameCtrl.text.trim();
              final c = int.tryParse(costCtrl.text.trim()) ?? 0;
              if (n.isEmpty) return;
              Navigator.pop(ctx, MaterialItem(name: n, cost: c));
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );

    if (result != null) {
      setState(() {
        if (isEdit) {
          _materials[index] = result;
        } else {
          _materials.add(result);
        }
      });
    }
  }

  void _copyReport(HppProduct p) {
    final text = '''
*RINGKASAN HPP: ${p.name}*
- Total Bahan Baku: ${formatRupiah(p.totalMaterialCost)}
- Kemasan & Operasional: ${formatRupiah(p.packagingAndOpsCost)}
- Total Modal Batch (${p.batchQty} unit): ${formatRupiah(p.totalBatchCost)}
- HPP per Unit: ${formatRupiah(p.hppPerUnit)}
- Biaya Admin/Pajak (${p.adminPct}%): ${formatRupiah(p.adminFeePerUnit)}/unit
- Target Margin: ${p.marginPct}%
- *Harga Jual Rekomendasi: ${formatRupiah(p.recommendedPrice)}*
- *Laba Bersih per Unit: ${formatRupiah(p.netProfitPerUnit)}*
- Total Profit per Batch: ${formatRupiah(p.totalBatchProfit)}
''';
    Clipboard.setData(ClipboardData(text: text.trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Ringkasan HPP disalin ke clipboard')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _buildCurrentProduct();
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kalkulator HPP Pro'),
        actions: [
          IconButton(
            tooltip: 'Salin Ringkasan',
            onPressed: () => _copyReport(p),
            icon: const Icon(Icons.copy_all_outlined),
          ),
          IconButton(
            tooltip: 'Simpan ke Katalog',
            onPressed: () async {
              await widget.onSave(p);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('"${p.name}" tersimpan di Katalog')),
                );
              }
            },
            icon: const Icon(Icons.save_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            color: cs.primaryContainer,
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Harga Jual Rekomendasi / Unit',
                    style: TextStyle(color: cs.onPrimaryContainer),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formatRupiah(p.recommendedPrice),
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: cs.onPrimaryContainer,
                        ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _MetricMini(
                        label: 'HPP / Unit',
                        value: formatRupiah(p.hppPerUnit),
                        color: cs.onPrimaryContainer,
                      ),
                      _MetricMini(
                        label: 'Laba / Unit',
                        value: formatRupiah(p.netProfitPerUnit),
                        color: cs.onPrimaryContainer,
                      ),
                      _MetricMini(
                        label: 'Profit Batch',
                        value: formatRupiah(p.totalBatchProfit),
                        color: cs.onPrimaryContainer,
                      ),
                    ],
                  ),
                  if (p.bepUnits > 0) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Estimasi BEP (Balik Modal Tetap): ${p.bepUnits} unit',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: cs.onPrimaryContainer,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameCtrl,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nama Produk',
              hintText: 'Misal: Rice Bowl Ayam Teriyaki',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Rincian Bahan Baku (${formatRupiah(p.totalMaterialCost)})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              TextButton.icon(
                onPressed: () => _addOrEditMaterial(),
                icon: const Icon(Icons.add),
                label: const Text('Tambah'),
              ),
            ],
          ),
          ..._materials.asMap().entries.map((entry) {
            final idx = entry.key;
            final item = entry.value;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                onTap: () => _addOrEditMaterial(idx),
                title: Text(item.name),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      formatRupiah(item.cost),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (_materials.length > 1)
                      IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () =>
                            setState(() => _materials.removeAt(idx)),
                      ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _opsCtrl,
                  onChanged: (_) => setState(() {}),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Kemasan & Ops (Rp)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _qtyCtrl,
                  onChanged: (_) => setState(() {}),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Hasil Produksi (Unit)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _marginCtrl,
                  onChanged: (_) => setState(() {}),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Target Margin (%)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _adminCtrl,
                  onChanged: (_) => setState(() {}),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Admin / Pajak (%)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _fixedCtrl,
            onChanged: (_) => setState(() {}),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Biaya Tetap / Sewa Alat (Opsional, untuk hitung BEP)',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricMini extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _MetricMini({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build
