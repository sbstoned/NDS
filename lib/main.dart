import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const NdsBarcodeApp());
}

enum ScanMode {
  receive,
  ship,
}

class ScanItem {
  String itemNumber;
  int quantity;
  int priceCents;
  final String timestamp;
  ScanMode mode;

  ScanItem({
    required this.itemNumber,
    required this.quantity,
    required this.priceCents,
    required this.timestamp,
    required this.mode,
  });

  int get signedQuantity {
    return mode == ScanMode.receive ? quantity : -quantity;
  }

  String get modeText {
    return mode == ScanMode.receive ? 'RECEIVE' : 'SHIP';
  }

  Map<String, dynamic> toJson() {
    return {
      'itemNumber': itemNumber,
      'quantity': quantity,
      'priceCents': priceCents,
      'timestamp': timestamp,
      'mode': mode.name,
    };
  }

  factory ScanItem.fromJson(Map<String, dynamic> json) {
    final savedMode = json['mode'] ?? 'ship';

    return ScanItem(
      itemNumber: json['itemNumber'] ?? '',
      quantity: json['quantity'] ?? 1,
      priceCents: json['priceCents'] ?? 0,
      timestamp: json['timestamp'] ?? '',
      mode: savedMode == 'receive' ? ScanMode.receive : ScanMode.ship,
    );
  }
}

class NdsBarcodeApp extends StatelessWidget {
  const NdsBarcodeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NDS Barcode Scanner',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const BarcodeHomePage(),
    );
  }
}

class BarcodeHomePage extends StatefulWidget {
  const BarcodeHomePage({super.key});

  @override
  State<BarcodeHomePage> createState() => _BarcodeHomePageState();
}

class _BarcodeHomePageState extends State<BarcodeHomePage> {
  final MobileScannerController scannerController = MobileScannerController(
    autoStart: true,
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  final TextEditingController orderFileNumberController =
  TextEditingController();
  final TextEditingController customerAccountNumberController =
  TextEditingController();
  final TextEditingController orderDateController = TextEditingController();
  final TextEditingController orderSourceController = TextEditingController();

  final TextEditingController manualItemController = TextEditingController();
  final TextEditingController quantityController =
  TextEditingController(text: '1');
  final TextEditingController priceController =
  TextEditingController(text: '0.00');

  List<ScanItem> scans = [];

  bool orderStarted = false;
  bool canScan = true;
  bool scannerEnabled = true;
  bool mergeDuplicates = true;

  ScanMode currentMode = ScanMode.ship;
  DateTime selectedOrderDate = DateTime.now();

  @override
  void initState() {
    super.initState();
    setDefaultOrderInfo();
    loadData();
  }

  Future<void> startCameraIfNeeded() async {
    if (!scannerEnabled) return;

    try {
      await scannerController.start();
    } catch (_) {
      // Camera may already be started.
    }
  }

  Future<void> stopCameraIfNeeded() async {
    try {
      await scannerController.stop();
    } catch (_) {
      // Camera may already be stopped.
    }
  }

  void setDefaultOrderInfo() {
    final now = DateTime.now();

    selectedOrderDate = now;
    orderFileNumberController.text = '';
    customerAccountNumberController.text = '';
    orderDateController.text = formatDisplayDate(now);
    orderSourceController.text =
    'WEBORD${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
  }

  String formatDisplayDate(DateTime date) {
    return '${date.month.toString().padLeft(2, '0')}/'
        '${date.day.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  String formatHeaderDate(DateTime date) {
    return '${date.month}${date.day.toString().padLeft(2, '0')}${date.year}';
  }

  Future<void> loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final savedScans = prefs.getStringList('saved_scans') ?? [];
    final savedMillis = prefs.getInt('order_date_millis');

    setState(() {
      orderStarted = prefs.getBool('order_started') ?? false;

      orderFileNumberController.text =
          prefs.getString('order_file_number') ??
              orderFileNumberController.text;

      customerAccountNumberController.text =
          prefs.getString('customer_account_number') ??
              customerAccountNumberController.text;

      if (savedMillis != null) {
        selectedOrderDate = DateTime.fromMillisecondsSinceEpoch(savedMillis);
        orderDateController.text = formatDisplayDate(selectedOrderDate);
      }

      orderSourceController.text =
          prefs.getString('order_source') ?? orderSourceController.text;

      scans = savedScans
          .map((item) => ScanItem.fromJson(jsonDecode(item)))
          .toList();

      scannerEnabled = true;
      canScan = true;
    });

    if (orderStarted) {
      await startCameraIfNeeded();
    }
  }

  Future<void> saveData() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = scans.map((scan) => jsonEncode(scan.toJson())).toList();

    await prefs.setBool('order_started', orderStarted);
    await prefs.setString(
      'order_file_number',
      orderFileNumberController.text.trim(),
    );
    await prefs.setString(
      'customer_account_number',
      customerAccountNumberController.text.trim(),
    );
    await prefs.setInt(
      'order_date_millis',
      selectedOrderDate.millisecondsSinceEpoch,
    );
    await prefs.setString(
      'order_source',
      orderSourceController.text.trim(),
    );
    await prefs.setStringList('saved_scans', encoded);
  }

  String onlyNumbers(String value) {
    return value.trim().replaceAll(RegExp(r'[^0-9]'), '');
  }

  String cleanOrderFileNumber() {
    final cleaned = onlyNumbers(orderFileNumberController.text);

    if (cleaned.isEmpty) return '000000';
    if (cleaned.length >= 6) return cleaned.substring(0, 6);

    return cleaned.padLeft(6, '0');
  }

  String cleanCustomerAccountNumber() {
    final cleaned = onlyNumbers(customerAccountNumberController.text);

    if (cleaned.isEmpty) return '000000';
    if (cleaned.length >= 6) return cleaned.substring(0, 6);

    return cleaned.padLeft(6, '0');
  }

  String cleanOrderSource() {
    final cleaned = orderSourceController.text.trim().replaceAll(' ', '');

    if (cleaned.isEmpty) {
      return 'WEBORD${selectedOrderDate.month.toString().padLeft(2, '0')}${selectedOrderDate.day.toString().padLeft(2, '0')}';
    }

    return cleaned.toUpperCase();
  }

  int priceTextToCents(String text) {
    final value = double.tryParse(text.trim()) ?? 0.0;
    return (value * 100).round();
  }

  String centsToPriceText(int cents) {
    return (cents / 100).toStringAsFixed(2);
  }

  String fixedItemNumber(String item) {
    final cleaned = onlyNumbers(item);

    if (cleaned.isEmpty) return '000000';

    if (cleaned.length == 6) {
      return cleaned;
    }

    if (cleaned.length > 6) {
      return cleaned.substring(0, 6);
    }

    return cleaned.padLeft(6, '0');
  }

  String fixedQty(int qty) {
    final safeQty = qty.abs();

    if (safeQty > 999) return '999';

    return safeQty.toString().padLeft(3, '0');
  }

  String fixedPrice(int cents) {
    final safeCents = cents.abs();

    if (safeCents > 9999999) return '9999999';

    return safeCents.toString().padLeft(7, '0');
  }

  bool orderInfoIsValid() {
    return cleanOrderFileNumber() != '000000' &&
        cleanCustomerAccountNumber() != '000000';
  }

  bool itemInfoIsValid(String item, int quantity) {
    final cleanedItem = onlyNumbers(item);

    if (cleanedItem.length < 6) {
      showMessage('Item number must be at least 6 digits.');
      return false;
    }

    if (quantity <= 0) {
      showMessage('Quantity must be greater than 0.');
      return false;
    }

    return true;
  }

  Future<void> pickOrderDate() async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: selectedOrderDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );

    if (pickedDate == null) return;

    setState(() {
      selectedOrderDate = pickedDate;
      orderDateController.text = formatDisplayDate(pickedDate);
      orderSourceController.text =
      'WEBORD${pickedDate.month.toString().padLeft(2, '0')}${pickedDate.day.toString().padLeft(2, '0')}';
    });

    await saveData();
  }

  Future<void> startOrder() async {
    if (!orderInfoIsValid()) {
      showMessage(
        'Enter a valid Order/File Number and Customer/Account Number first.',
      );
      return;
    }

    setState(() {
      orderStarted = true;
      scannerEnabled = true;
      canScan = true;
    });

    await saveData();
    await startCameraIfNeeded();
  }

  Future<void> resetOrder() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) {
        return AlertDialog(
          title: const Text('Start New Order?'),
          content: const Text(
            'This clears the current scanned list and starts over.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Start New'),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    await stopCameraIfNeeded();

    setState(() {
      scans.clear();
      orderStarted = false;
      scannerEnabled = true;
      canScan = true;
      setDefaultOrderInfo();
    });

    await saveData();
  }

  Future<void> addScan({
    required String itemNumber,
    required int quantity,
    required int priceCents,
    required ScanMode mode,
  }) async {
    if (!orderStarted) {
      showMessage('Start an order first.');
      return;
    }

    if (!itemInfoIsValid(itemNumber, quantity)) return;

    final cleanItem = fixedItemNumber(itemNumber);

    setState(() {
      if (mergeDuplicates) {
        final existingIndex = scans.indexWhere(
              (scan) =>
          fixedItemNumber(scan.itemNumber) == cleanItem &&
              scan.mode == mode,
        );

        if (existingIndex != -1) {
          scans[existingIndex].quantity += quantity;
          scans[existingIndex].priceCents = priceCents;
          return;
        }
      }

      scans.insert(
        0,
        ScanItem(
          itemNumber: cleanItem,
          quantity: quantity,
          priceCents: priceCents,
          timestamp: DateTime.now().toString(),
          mode: mode,
        ),
      );
    });

    await saveData();
  }

  void handleBarcode(String barcode) {
    if (!orderStarted) {
      showMessage(
        'Enter order header info and press Start Scanning first.',
      );
      return;
    }

    if (!scannerEnabled) return;
    if (!canScan) return;

    setState(() {
      canScan = false;
      quantityController.text = '1';
      priceController.text = '0.00';
    });

    showItemDialog(
      title: 'Scanned Item',
      itemNumber: fixedItemNumber(barcode),
      isManual: false,
    );
  }

  void showItemDialog({
    required String title,
    required String itemNumber,
    required bool isManual,
  }) {
    ScanMode selectedMode = currentMode;

    if (isManual) {
      manualItemController.text = itemNumber;
    }

    showDialog(
      context: context,
      barrierDismissible: !isManual,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(title),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isManual)
                      TextField(
                        controller: manualItemController,
                        enableSuggestions: false,
                        autocorrect: false,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Item Number',
                          helperText: '6-digit NDS item number',
                          border: OutlineInputBorder(),
                        ),
                      )
                    else
                      SelectableText(
                        'Item Number: $itemNumber',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    const SizedBox(height: 12),
                    SegmentedButton<ScanMode>(
                      segments: const [
                        ButtonSegment(
                          value: ScanMode.receive,
                          label: Text('Receive +'),
                          icon: Icon(Icons.add),
                        ),
                        ButtonSegment(
                          value: ScanMode.ship,
                          label: Text('Ship -'),
                          icon: Icon(Icons.remove),
                        ),
                      ],
                      selected: {selectedMode},
                      onSelectionChanged: (selection) {
                        setDialogState(() {
                          selectedMode = selection.first;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: quantityController,
                      enableSuggestions: false,
                      autocorrect: false,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Quantity',
                        helperText: 'Exports as 3 digits, example 001',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: priceController,
                      enableSuggestions: false,
                      autocorrect: false,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Price',
                        hintText: '49.98',
                        helperText: 'Exports as cents, example 0004998',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);

                    if (!isManual) {
                      unlockScannerSoon();
                    }
                  },
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final enteredItem =
                    isManual ? manualItemController.text.trim() : itemNumber;

                    final quantity =
                        int.tryParse(quantityController.text.trim()) ?? 1;

                    final priceCents = priceTextToCents(priceController.text);

                    await addScan(
                      itemNumber: enteredItem,
                      quantity: quantity,
                      priceCents: priceCents,
                      mode: selectedMode,
                    );

                    if (mounted) {
                      Navigator.pop(context);
                    }

                    if (!isManual) {
                      unlockScannerSoon();
                    }
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    ).then((_) {
      if (!isManual) {
        unlockScannerSoon();
      }
    });
  }

  void unlockScannerSoon() {
    Future.delayed(const Duration(seconds: 1), () {
      if (mounted) {
        setState(() {
          canScan = true;
        });

        if (scannerEnabled && orderStarted) {
          startCameraIfNeeded();
        }
      }
    });
  }

  void showManualEntryDialog() {
    if (!orderStarted) {
      showMessage('Start an order first.');
      return;
    }

    manualItemController.clear();
    quantityController.text = '1';
    priceController.text = '0.00';

    showItemDialog(
      title: 'Manual Item Entry',
      itemNumber: '',
      isManual: true,
    );
  }

  Future<void> editScan(int index) async {
    manualItemController.text = scans[index].itemNumber;
    quantityController.text = scans[index].quantity.toString();
    priceController.text = centsToPriceText(scans[index].priceCents);

    ScanMode selectedMode = scans[index].mode;

    showDialog(
      context: context,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Edit Line Item'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: manualItemController,
                      enableSuggestions: false,
                      autocorrect: false,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Item Number',
                        helperText: '6-digit NDS item number',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<ScanMode>(
                      segments: const [
                        ButtonSegment(
                          value: ScanMode.receive,
                          label: Text('Receive +'),
                          icon: Icon(Icons.add),
                        ),
                        ButtonSegment(
                          value: ScanMode.ship,
                          label: Text('Ship -'),
                          icon: Icon(Icons.remove),
                        ),
                      ],
                      selected: {selectedMode},
                      onSelectionChanged: (selection) {
                        setDialogState(() {
                          selectedMode = selection.first;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: quantityController,
                      enableSuggestions: false,
                      autocorrect: false,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Quantity',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: priceController,
                      enableSuggestions: false,
                      autocorrect: false,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Price',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final item = manualItemController.text.trim();
                    final quantity =
                        int.tryParse(quantityController.text.trim()) ?? 1;
                    final priceCents = priceTextToCents(priceController.text);

                    if (!itemInfoIsValid(item, quantity)) return;

                    setState(() {
                      scans[index].itemNumber = fixedItemNumber(item);
                      scans[index].quantity = quantity;
                      scans[index].priceCents = priceCents;
                      scans[index].mode = selectedMode;
                    });

                    await saveData();

                    if (mounted) {
                      Navigator.pop(context);
                    }
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> deleteScan(int index) async {
    setState(() {
      scans.removeAt(index);
    });

    await saveData();
  }

  String buildOrdSalesOrder() {
    final now = DateTime.now();

    final fileDate =
        '${now.month.toString().padLeft(2, '0')}/${now.day.toString().padLeft(2, '0')}/${now.year}';

    int hour = now.hour;
    final amPm = hour >= 12 ? 'PM' : 'AM';

    if (hour == 0) {
      hour = 12;
    } else if (hour > 12) {
      hour -= 12;
    }

    final fileTime =
        '${hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')} $amPm';

    final orderFileNumber = cleanOrderFileNumber();
    final customerAccountNumber = cleanCustomerAccountNumber();
    final headerDate = formatHeaderDate(selectedOrderDate);
    final orderSource = cleanOrderSource();

    final lines = <String>[];

    lines.add(
      'WEBSITE SALES ORDER $fileDate $fileTime     ${scans.length}',
    );

    lines.add(
      'H$orderFileNumber     $customerAccountNumber$headerDate$orderSource                                                                         ',
    );

    for (final scan in scans.reversed) {
      final item = fixedItemNumber(scan.itemNumber);
      final qty = fixedQty(scan.quantity);
      final price = fixedPrice(scan.priceCents);

      lines.add(
        'D$orderFileNumber     $item$qty$price ',
      );
    }

    return lines.join('\r\n');
  }

  String buildOrdFileName() {
    return 'O${cleanOrderFileNumber()}.ord';
  }

  Future<void> shareOrdFile() async {
    final ordText = buildOrdSalesOrder();
    final fileName = buildOrdFileName();

    final bytes = Uint8List.fromList(utf8.encode(ordText));

    final file = XFile.fromData(
      bytes,
      name: fileName,
      mimeType: 'text/plain',
    );

    await Share.shareXFiles(
      [file],
      subject: fileName,
      text: 'NDS .ORD file export',
    );
  }

  String buildCsv() {
    final buffer = StringBuffer();

    buffer.writeln(
      'OrderFileNumber,CustomerAccountNumber,OrderDate,OrderSource,Mode,ItemNumber,Quantity,SignedQuantity,Price,Timestamp',
    );

    for (final scan in scans) {
      buffer.writeln(
        '${cleanOrderFileNumber()},${cleanCustomerAccountNumber()},${formatHeaderDate(selectedOrderDate)},${cleanOrderSource()},${scan.modeText},${scan.itemNumber},${scan.quantity},${scan.signedQuantity},${centsToPriceText(scan.priceCents)},${scan.timestamp}',
      );
    }

    return buffer.toString();
  }

  String buildInventoryAdjustmentTxt() {
    final buffer = StringBuffer();

    for (final scan in scans.reversed) {
      buffer.writeln('${scan.itemNumber},${scan.signedQuantity}');
    }

    return buffer.toString();
  }

  void showExportPreview(String title, String data) {
    showDialog(
      context: context,
      builder: (_) {
        return AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: SelectableText(data.isEmpty ? 'No scans yet' : data),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            ElevatedButton(
              onPressed: () {
                Share.share(data);
              },
              child: const Text('Share Text'),
            ),
          ],
        );
      },
    );
  }

  void showExportMenu() {
    showModalBottomSheet(
      context: context,
      builder: (_) {
        return SafeArea(
          child: Wrap(
            children: [
              ListTile(
                leading: const Icon(Icons.attach_file),
                title: const Text('Share Actual .ORD File'),
                subtitle: Text(buildOrdFileName()),
                onTap: () async {
                  Navigator.pop(context);
                  await shareOrdFile();
                },
              ),
              ListTile(
                leading: const Icon(Icons.receipt_long),
                title: const Text('Preview NDS .ORD Text'),
                subtitle: const Text('View fixed-width order text'),
                onTap: () {
                  Navigator.pop(context);
                  showExportPreview(
                    'NDS .ORD Export',
                    buildOrdSalesOrder(),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.sync_alt),
                title: const Text('Preview / Share Inventory Adjustment TXT'),
                subtitle: const Text('Receive positive, Ship negative'),
                onTap: () {
                  Navigator.pop(context);
                  showExportPreview(
                    'Inventory Adjustment TXT',
                    buildInventoryAdjustmentTxt(),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.table_chart),
                title: const Text('Preview / Share CSV Backup'),
                subtitle: const Text('Readable backup log'),
                onTap: () {
                  Navigator.pop(context);
                  showExportPreview('CSV Export', buildCsv());
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
      ),
    );
  }

  Widget buildOrderSetupScreen() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('NDS Barcode Scanner'),
      ),
      body: Center(
        child: Card(
          margin: const EdgeInsets.all(24),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.receipt_long, size: 64),
                  const SizedBox(height: 12),
                  const Text(
                    'Start New NDS Order',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Enter the order header info first. Then scan items and export an .ORD file.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: orderFileNumberController,
                    enableSuggestions: false,
                    autocorrect: false,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Order/File Number',
                      hintText: '936125',
                      helperText: 'Used after H and D in the .ORD file',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: customerAccountNumberController,
                    enableSuggestions: false,
                    autocorrect: false,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Customer/Account Number',
                      hintText: '290620',
                      helperText: 'Used in the H line after the order number',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: orderDateController,
                    readOnly: true,
                    decoration: const InputDecoration(
                      labelText: 'Order Date',
                      helperText: 'Tap to choose date from calendar',
                      suffixIcon: Icon(Icons.calendar_month),
                      border: OutlineInputBorder(),
                    ),
                    onTap: pickOrderDate,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: orderSourceController,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Order Source',
                      hintText: 'WEBORD0527',
                      helperText: 'Example: WEBORD0527',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: startOrder,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Start Scanning'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildScannerWidget() {
    return MobileScanner(
      controller: scannerController,
      onDetect: (capture) {
        if (capture.barcodes.isEmpty) return;

        final barcode = capture.barcodes.first.rawValue;

        if (barcode != null && barcode.trim().isNotEmpty) {
          handleBarcode(barcode);
        }
      },
    );
  }

  Future<void> toggleScanner() async {
    if (scannerEnabled) {
      await stopCameraIfNeeded();

      setState(() {
        scannerEnabled = false;
      });
    } else {
      setState(() {
        scannerEnabled = true;
        canScan = true;
      });

      await startCameraIfNeeded();
    }
  }

  @override
  void dispose() {
    scannerController.dispose();

    orderFileNumberController.dispose();
    customerAccountNumberController.dispose();
    orderDateController.dispose();
    orderSourceController.dispose();

    manualItemController.dispose();
    quantityController.dispose();
    priceController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!orderStarted) {
      return buildOrderSetupScreen();
    }

    final totalReceive = scans
        .where((scan) => scan.mode == ScanMode.receive)
        .fold<int>(0, (total, scan) => total + scan.quantity);

    final totalShip = scans
        .where((scan) => scan.mode == ScanMode.ship)
        .fold<int>(0, (total, scan) => total + scan.quantity);

    final netQuantity = totalReceive - totalShip;

    return Scaffold(
      appBar: AppBar(
        title: const Text('NDS Barcode Scanner'),
        actions: [
          IconButton(
            tooltip: 'Manual Entry',
            icon: const Icon(Icons.add_box),
            onPressed: showManualEntryDialog,
          ),
          IconButton(
            tooltip: scannerEnabled ? 'Disable Scanner' : 'Enable Scanner',
            icon: Icon(scannerEnabled ? Icons.videocam : Icons.videocam_off),
            onPressed: toggleScanner,
          ),
          IconButton(
            tooltip: 'Export',
            icon: const Icon(Icons.ios_share),
            onPressed: showExportMenu,
          ),
          IconButton(
            tooltip: 'Start New Order',
            icon: const Icon(Icons.note_add),
            onPressed: resetOrder,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            color: Colors.blue.shade50,
            child: Text(
              'Order/File: ${cleanOrderFileNumber()}    Account: ${cleanCustomerAccountNumber()}    Date: ${formatHeaderDate(selectedOrderDate)}    Source: ${cleanOrderSource()}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: SegmentedButton<ScanMode>(
              segments: const [
                ButtonSegment(
                  value: ScanMode.receive,
                  label: Text('Receive +'),
                  icon: Icon(Icons.add),
                ),
                ButtonSegment(
                  value: ScanMode.ship,
                  label: Text('Ship -'),
                  icon: Icon(Icons.remove),
                ),
              ],
              selected: {currentMode},
              onSelectionChanged: (selection) {
                setState(() {
                  currentMode = selection.first;
                });
              },
            ),
          ),
          Expanded(
            flex: 3,
            child: scannerEnabled
                ? buildScannerWidget()
                : Center(
              child: ElevatedButton.icon(
                onPressed: toggleScanner,
                icon: const Icon(Icons.videocam),
                label: const Text('Turn Camera Back On'),
              ),
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            color: Colors.grey.shade100,
            child: Text(
              'Lines: ${scans.length}    Receive: $totalReceive    Ship: $totalShip    Net: $netQuantity',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          SwitchListTile(
            title: const Text('Merge duplicate item numbers by mode'),
            value: mergeDuplicates,
            onChanged: (value) {
              setState(() {
                mergeDuplicates = value;
              });
            },
          ),
          Expanded(
            flex: 4,
            child: scans.isEmpty
                ? const Center(
              child: Text('No scans yet'),
            )
                : ListView.builder(
              itemCount: scans.length,
              itemBuilder: (context, index) {
                final scan = scans[index];

                final isReceive = scan.mode == ScanMode.receive;

                return Card(
                  color: isReceive
                      ? Colors.green.shade50
                      : Colors.red.shade50,
                  margin: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: ListTile(
                    leading: Icon(
                      isReceive
                          ? Icons.add_circle
                          : Icons.remove_circle,
                      color: isReceive ? Colors.green : Colors.red,
                    ),
                    title: Text('Item #: ${scan.itemNumber}'),
                    subtitle: Text(
                      '${scan.modeText}   Qty: ${scan.quantity}   Signed: ${scan.signedQuantity}\nPrice: \$${centsToPriceText(scan.priceCents)}   ${scan.timestamp.split(".").first}',
                    ),
                    isThreeLine: true,
                    onTap: () => editScan(index),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete),
                      onPressed: () => deleteScan(index),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}