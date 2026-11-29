import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:image_picker/image_picker.dart';
import 'backend.dart';
import 'auth_screens.dart';
import 'ui_kit.dart';
import 'firebase_config.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: firebaseOptions);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Initialize Firebase
  await Firebase.initializeApp(options: firebaseOptions);
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
  
  // Initialize Backend (Supabase, Session, Live Sync)
  await Backend.init();
  
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    const primaryColor = Color(0xFF0052CC);
    
    return MaterialApp(
      title: 'DMC - ديالا للمعدات الطبية',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: Backend.messengerKey,
      theme: appTheme(
        seed: primaryColor,
        style: KitStyle.modern,
        brightness: Brightness.light,
      ),
      darkTheme: appTheme(
        seed: primaryColor,
        style: KitStyle.modern,
        brightness: Brightness.dark,
      ),
      themeMode: ThemeMode.system,
      home: AuthGate(
        brand: const AuthBrand(
          name: 'DMC ديالا',
          tagline: 'DIALA MEDICAL & CHEMICAL EQUIPMENT',
          icon: Icons.biotech_rounded,
        ),
        home: const MainShell(),
      ),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  @override
  void initState() {
    super.initState();
    _setupNotifications();
  }

  Future<void> _setupNotifications() async {
    final messaging = FirebaseMessaging.instance;
    
    final settings = await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    
    if (settings.authorizationStatus == AuthorizationStatus.authorized) {
      final token = await messaging.getToken();
      if (token != null) {
        try {
          await Backend.rpc('dmc_register_device', {
            'device_token': token,
            'app_name': 'customer',
          });
        } catch (e) {
          debugPrint('Push registration error: $e');
        }
      }
    }

    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      if (message.notification != null) {
        Backend.toast(message.notification!.title ?? 'تنبيه جديد');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AppNavShell(
      tabs: [
        const NavTab(
          label: 'الرئيسية',
          icon: Icons.home_rounded,
          page: HomeScreen(),
        ),
        const NavTab(
          label: 'السلة',
          icon: Icons.shopping_basket_rounded,
          page: CartScreen(),
        ),
        const NavTab(
          label: 'طلباتي',
          icon: Icons.assignment_rounded,
          page: OrdersScreen(),
        ),
        NavTab(
          label: 'الإشعارات',
          icon: Icons.notifications_rounded,
          page: const NotificationsScreen(),
          badge: Backend.unread,
        ),
        const NavTab(
          label: 'حسابي',
          icon: Icons.person_rounded,
          page: ProfileScreen(),
        ),
      ],
    );
  }
}

// ============================================================================
// HOME SCREEN
// ============================================================================

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _searchQuery = '';

  void _openProductDetail(Map<String, dynamic> product, double exchangeRate) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductDetailScreen(
          product: product,
          exchangeRate: exchangeRate,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LiveQuery<List<Map<String, dynamic>>>(
      load: () => Backend.list(T.settings),
      builder: (context, settingsRows) {
        final double exchangeRate = settingsRows.isNotEmpty
            ? (settingsRows.first['usd_exchange_rate'] as num?)?.toDouble() ?? 2750.0
            : 2750.0;

        return LiveQuery<List<Map<String, dynamic>>>(
          load: () => Backend.list(
            T.products,
            filters: {'is_active': 'eq.true'},
            order: 'created_at.desc',
          ),
          builder: (context, products) {
            final filtered = products.where((p) {
              final name = (p['name'] ?? '').toString().toLowerCase();
              return name.contains(_searchQuery.toLowerCase());
            }).toList();

            return AppPage(
              title: 'DMC ديالا',
              subtitle: 'المعدات والمستهلكات الطبية',
              actions: [
                _CartBadge(),
              ],
              body: ListView(
                padding: const EdgeInsets.all(Gap.md),
                children: [
                  HeroHeader(
                    greeting: 'مرحباً بك في ديالا',
                    title: 'المعدات الطبية والكيميائية',
                    subtitle: 'DIALA MEDICAL & CHEMICAL EQUIPMENT',
                    avatarName: Backend.fullName,
                  ),
                  const SizedBox(height: Gap.md),
                  UsdRateBadge(rate: exchangeRate),
                  const SizedBox(height: Gap.md),
                  AppSearch(
                    onChanged: (val) => setState(() => _searchQuery = val),
                  ),
                  const SizedBox(height: Gap.lg),
                  const SectionHeader('قائمة المنتجات'),
                  const SizedBox(height: Gap.sm),
                  if (filtered.isEmpty)
                    const EmptyState(
                      title: 'لا توجد منتجات',
                      message: 'لم يتم العثور على منتجات تطابق بحثك.',
                      icon: Icons.inventory_2_outlined,
                    )
                  else
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        childAspectRatio: 0.68,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                      ),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final product = filtered[index];
                        return Appear(
                          index: index,
                          child: DmcProductCard(
                            product: product,
                            exchangeRate: exchangeRate,
                            onTap: () => _openProductDetail(product, exchangeRate),
                            onAddToCart: () => _openProductDetail(product, exchangeRate),
                          ),
                        );
                      },
                    ),
                  const SizedBox(height: Gap.xl),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _CartBadge extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return LiveQuery<List<Map<String, dynamic>>>(
      load: () => Backend.list(
        T.cartItems,
        filters: {'customer_id': 'eq.${Backend.userId}'},
      ),
      builder: (context, items) {
        final count = items.length;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            IconButton(
              icon: const Icon(Icons.shopping_cart_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CartScreen()),
              ),
            ),
            if (count > 0)
              Positioned(
                top: 8,
                right: 8,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.error,
                    shape: BoxShape.circle,
                  ),
                  constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                  child: Text(
                    '$count',
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

// ============================================================================
// PRODUCT DETAIL SCREEN
// ============================================================================

class ProductDetailScreen extends StatefulWidget {
  final Map<String, dynamic> product;
  final double exchangeRate;

  const ProductDetailScreen({
    super.key,
    required this.product,
    required this.exchangeRate,
  });

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  int _qty = 1;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final double usdPrice = (p['price_usd'] as num?)?.toDouble() ?? 0.0;
    final double priceSdg = usdPrice * widget.exchangeRate;
    final int stock = (p['stock_quantity'] as num?)?.toInt() ?? 0;
    final bool isSoldOut = stock <= 0 || (p['is_active'] == false);

    return AppPage(
      title: 'تفاصيل المنتج',
      subtitle: p['name'] ?? '',
      back: true,
      actions: [
        IconButton(
          icon: const Icon(Icons.shopping_cart_outlined),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const CartScreen()),
          ),
        ),
      ],
      bottom: CheckoutBar(
        label: isSoldOut ? 'المنتج غير متوفر' : 'إضافة إلى السلة',
        total: priceSdg * _qty,
        onPressed: isSoldOut
            ? null
            : () async {
                setState(() => _busy = true);
                try {
                  final existing = await Backend.list(
                    T.cartItems,
                    filters: {
                      'customer_id': 'eq.${Backend.userId}',
                      'product_id': 'eq.${p['id']}',
                    },
                  );

                  if (existing.isNotEmpty) {
                    final currentQty = (existing.first['quantity'] as num?)?.toInt() ?? 0;
                    await Backend.update(T.cartItems, existing.first['id'], {
                      'quantity': currentQty + _qty,
                    });
                  } else {
                    await Backend.insert(T.cartItems, {
                      'customer_id': Backend.userId,
                      'product_id': p['id'],
                      'quantity': _qty,
                    });
                  }
                  Backend.toast('تمت إضافة $_qty من "${p['name']}" إلى السلة');
                  if (mounted) Navigator.pop(context);
                } catch (e) {
                  Backend.toast('حدث خطأ أثناء إضافة المنتج للسلة');
                } finally {
                  if (mounted) setState(() => _busy = false);
                }
              },
        busy: _busy,
      ),
      body: ListView(
        padding: const EdgeInsets.all(Gap.md),
        children: [
          AppCard(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Radii.md),
              child: AppImage(
                p['image_url'] ?? '',
                height: 250,
                width: double.infinity,
              ),
            ),
          ),
          const SizedBox(height: Gap.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  p['name'] ?? '',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: Gap.sm),
              StatusBadge(
                isSoldOut ? 'نفذت الكمية' : 'متوفر بالمخزن',
                tone: isSoldOut ? Tone.danger : Tone.success,
              ),
            ],
          ),
          const SizedBox(height: Gap.sm),
          AppCard(
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('السعر بالجنيه السوداني:', style: TextStyle(fontWeight: FontWeight.w600)),
                    PriceTag(priceSdg, large: true),
                  ],
                ),
                const Divider(height: Gap.md),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('السعر بالدولار الأمريكي:', style: TextStyle(color: Colors.grey)),
                    Text(
                      '\$${usdPrice.toStringAsFixed(2)} USD',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ],
                ),
                const SizedBox(height: Gap.xs),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('سعر الصرف المعتمد:', style: TextStyle(color: Colors.grey, fontSize: 13)),
                    Text(
                      '1 USD = ${money(widget.exchangeRate)}',
                      style: const TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.md),
          const SectionHeader('تفاصيل ومواصفات المنتج'),
          const SizedBox(height: Gap.xs),
          AppCard(
            child: Text(
              (p['description'] != null && (p['description'] as String).trim().isNotEmpty)
                  ? p['description']
                  : 'معدات ومستلزمات طبية وكيميائية معتمدة وعالية الجودة من شركة ديالا للمعدات الطبية.',
              style: const TextStyle(fontSize: 15, height: 1.6),
            ),
          ),
          const SizedBox(height: Gap.lg),
          if (!isSoldOut) ...[
            const SectionHeader('تحديد الكمية المطلوبة'),
            const SizedBox(height: Gap.xs),
            AppCard(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('الكمية', style: TextStyle(fontWeight: FontWeight.bold)),
                      if (stock > 0)
                        Text(
                          'المتوفر بالمخزن: $stock قطعة',
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                    ],
                  ),
                  QuantityStepper(
                    value: _qty,
                    onChanged: (v) {
                      if (v >= 1 && (stock <= 0 || v <= stock)) {
                        setState(() => _qty = v);
                      } else if (v > stock) {
                        Backend.toast('الكمية المطلوبة تتجاوز المخزون ($stock)');
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 60),
        ],
      ),
    );
  }
}

// ============================================================================
// CART SCREEN
// ============================================================================

class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'سلة المشتريات',
      subtitle: 'تأكد من الكميات قبل إتمام الطلب',
      body: LiveQuery<List<Map<String, dynamic>>>(
        load: () async {
          final cartItems = await Backend.list(
            T.cartItems,
            filters: {'customer_id': 'eq.${Backend.userId}'},
          );
          if (cartItems.isEmpty) return [];

          final settings = await Backend.list(T.settings);
          final rate = settings.isNotEmpty ? (settings.first['usd_exchange_rate'] as num).toDouble() : 2750.0;

          final productIds = cartItems.map((e) => e['product_id']).toList();
          final products = await Backend.list(T.products, filters: {'id': 'in.(${productIds.join(',')})'});
          final productMap = {for (var p in products) p['id']: p};

          return cartItems.map((item) {
            final p = productMap[item['product_id']];
            return {
              ...item,
              'product': p,
              'rate': rate,
            };
          }).toList();
        },
        empty: (rows) => rows.isEmpty,
        emptyText: 'سلة المشتريات فارغة',
        builder: (context, items) {
          final rate = items.first['rate'] as double;
          final totalSdg = items.fold<double>(0, (sum, item) {
            final p = item['product'] as Map<String, dynamic>?;
            final qty = (item['quantity'] as num).toInt();
            final priceUsd = (p?['price_usd'] as num?)?.toDouble() ?? 0.0;
            return sum + (priceUsd * rate * qty);
          });

          return Column(
            children: [
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(Gap.md),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final p = item['product'] as Map<String, dynamic>?;
                    final qty = (item['quantity'] as num).toInt();
                    final priceSdg = ((p?['price_usd'] as num?)?.toDouble() ?? 0.0) * rate;

                    return Appear(
                      index: index,
                      child: AppCard(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(Radii.md),
                              child: AppImage(p?['image_url'] ?? '', width: 70, height: 70),
                            ),
                            Gap.w12,
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(p?['name'] ?? 'منتج', style: const TextStyle(fontWeight: FontWeight.bold)),
                                  Text(money(priceSdg), style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                                ],
                              ),
                            ),
                            Column(
                              children: [
                                QuantityStepper(
                                  value: qty,
                                  onChanged: (v) async {
                                    if (v > 0) {
                                      await Backend.update(T.cartItems, item['id'], {'quantity': v});
                                    } else {
                                      await Backend.delete(T.cartItems, item['id']);
                                    }
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                                  onPressed: () => Backend.delete(T.cartItems, item['id']),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              CheckoutBar(
                label: 'إتمام الطلب',
                total: totalSdg,
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CheckoutScreen(
                        cartItems: items,
                        totalSdg: totalSdg,
                        appliedRate: rate,
                      ),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

// ============================================================================
// CHECKOUT SCREEN
// ============================================================================

class CheckoutScreen extends StatefulWidget {
  final List<Map<String, dynamic>> cartItems;
  final double totalSdg;
  final double appliedRate;

  const CheckoutScreen({
    super.key,
    required this.cartItems,
    required this.totalSdg,
    required this.appliedRate,
  });

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final _phoneController = TextEditingController(text: Backend.phone);
  final _addressController = TextEditingController();
  final _senderNameController = TextEditingController();
  
  String _deliveryMethod = 'pickup'; // pickup, delivery
  String _city = 'عطبره'; // عطبره, الدامر, ابوحمد, بربر, شندي
  String _paymentMethod = 'bank_of_khartoum'; // cod, bank_of_khartoum
  String? _receiptUrl;
  bool _isUploading = false;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _phoneController.dispose();
    _addressController.dispose();
    _senderNameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_phoneController.text.trim().isEmpty) {
      Backend.toast('يرجى إدخال رقم الهاتف السوداني');
      return;
    }
    if (_paymentMethod == 'bank_of_khartoum' && (_receiptUrl == null || _senderNameController.text.trim().isEmpty)) {
      Backend.toast('يرجى إرفاق إشعار التحويل واسم المحول');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final orderNum = 'DMC-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
      
      final order = await Backend.insert(T.orders, {
        'order_number': orderNum,
        'customer_id': Backend.userId,
        'customer_name': Backend.fullName,
        'customer_phone': _phoneController.text.trim(),
        'delivery_method': _deliveryMethod,
        'city': _deliveryMethod == 'delivery' ? _city : null,
        'delivery_address': _deliveryMethod == 'delivery' ? _addressController.text.trim() : null,
        'payment_method': _paymentMethod,
        'usd_exchange_rate_applied': widget.appliedRate,
        'total_sdg': widget.totalSdg,
        'transfer_sender_name': _paymentMethod == 'bank_of_khartoum' ? _senderNameController.text.trim() : null,
        'transfer_receipt_url': _receiptUrl,
        'status': _paymentMethod == 'bank_of_khartoum' ? 'pending_payment_review' : 'processing',
      });

      final List<Map<String, dynamic>> items = [];
      for (var item in widget.cartItems) {
        final p = item['product'] as Map<String, dynamic>;
        final qty = (item['quantity'] as num).toInt();
        final priceUsd = (p['price_usd'] as num).toDouble();
        final priceSdg = priceUsd * widget.appliedRate;
        
        items.add({
          'order_id': order['id'],
          'product_id': p['id'],
          'product_name': p['name'],
          'quantity': qty,
          'price_usd': priceUsd,
          'price_sdg': priceSdg,
          'subtotal_sdg': priceSdg * qty,
        });
        
        await Backend.delete(T.cartItems, item['id']);
      }
      await Backend.insertMany(T.orderItems, items);

      await Backend.notify(
        toRole: 'admin',
        title: 'طلب جديد بانتظار مطابقة التحويل',
        body: 'قام ${Backend.fullName} بطلب جديد بقيمة ${money(widget.totalSdg)}',
      );

      Backend.toast('تم إرسال طلبك بنجاح');
      if (mounted) Navigator.popUntil(context, (r) => r.isFirst);
    } catch (e) {
      Backend.toast('حدث خطأ أثناء إرسال الطلب');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'إتمام الطلب',
      back: true,
      bottom: CheckoutBar(
        label: 'تأكيد الطلب',
        total: widget.totalSdg,
        onPressed: _submit,
        busy: _isSubmitting,
      ),
      body: ListView(
        padding: const EdgeInsets.all(Gap.md),
        children: [
          const SectionHeader('معلومات التواصل'),
          AppField(label: 'رقم الهاتف السوداني', controller: _phoneController, icon: Icons.phone, keyboard: TextInputType.phone),
          const SizedBox(height: Gap.lg),
          
          const SectionHeader('طريقة الاستلام'),
          ChoiceRow(
            options: const {'pickup': 'استلام من المحل', 'delivery': 'توصيل'},
            selected: _deliveryMethod,
            onSelected: (v) => setState(() => _deliveryMethod = v),
          ),
          if (_deliveryMethod == 'delivery') ...[
            const SizedBox(height: Gap.md),
            ChoiceRow(
              options: const {'عطبره': 'عطبرة', 'الدامر': 'الدامر', 'ابوحمد': 'أبوحمد', 'بربر': 'بربر', 'شندي': 'شندي'},
              selected: _city,
              onSelected: (v) => setState(() => _city = v),
            ),
            const SizedBox(height: Gap.md),
            AppField(label: 'العنوان بالتفصيل', controller: _addressController, icon: Icons.location_on, lines: 2),
          ],
          const SizedBox(height: Gap.lg),

          const SectionHeader('طريقة الدفع'),
          ChoiceRow(
            options: const {'bank_of_khartoum': 'بنك الخرطوم', 'cod': 'عند الاستلام'},
            selected: _paymentMethod,
            onSelected: (v) => setState(() => _paymentMethod = v),
          ),
          if (_paymentMethod == 'bank_of_khartoum') ...[
            const SizedBox(height: Gap.md),
            LiveQuery<List<Map<String, dynamic>>>(
              load: () => Backend.list(T.settings),
              builder: (context, rows) {
                final s = rows.isNotEmpty ? rows.first : {};
                return InfoBanner(
                  'الاسم: ${s['bok_account_name'] ?? 'ديالا للمعدات الطبية'}\nرقم الحساب: ${s['bok_account_number'] ?? '123456789'}',
                  title: 'بيانات الحساب',
                  tone: Tone.info,
                );
              },
            ),
            const SizedBox(height: Gap.md),
            AppField(label: 'اسم المحول (للمطابقة)', controller: _senderNameController, icon: Icons.person),
            const SizedBox(height: Gap.md),
            AppCard(
              onTap: () async {
                setState(() => _isUploading = true);
                final url = await pickAndUploadReceipt(ImageSource.gallery);
                if (mounted) setState(() { _receiptUrl = url; _isUploading = false; });
              },
              child: _receiptUrl == null 
                ? Center(
                    child: _isUploading 
                      ? const CircularProgressIndicator() 
                      : const Column(
                          children: [
                            Icon(Icons.upload_file, size: 40),
                            SizedBox(height: Gap.sm),
                            Text('ارفق صورة الإشعار'),
                          ],
                        ),
                  )
                : AppImage(_receiptUrl!, height: 150, width: double.infinity),
            ),
          ],
          const SizedBox(height: 48),
        ],
      ),
    );
  }
}

// ============================================================================
// ORDERS SCREEN & DETAIL
// ============================================================================

class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'طلباتي',
      subtitle: 'متابعة حالة طلباتك الحالية والسابقة',
      body: LiveQuery<List<Map<String, dynamic>>>(
        load: () => Backend.list(
          T.orders,
          filters: {'customer_id': 'eq.${Backend.userId}'},
          order: 'created_at.desc',
        ),
        empty: (rows) => rows.isEmpty,
        emptyText: 'لا توجد طلبات بعد',
        builder: (context, orders) {
          return ListView.separated(
            padding: const EdgeInsets.all(Gap.md),
            itemCount: orders.length,
            separatorBuilder: (_, _) => Gap.h12,
            itemBuilder: (context, index) {
              final order = orders[index];
              return Appear(
                index: index,
                child: DmcOrderCard(
                  order: order,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => OrderDetailScreen(order: order)),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class OrderDetailScreen extends StatelessWidget {
  final Map<String, dynamic> order;

  const OrderDetailScreen({super.key, required this.order});

  @override
  Widget build(BuildContext context) {
    final status = order['status'] ?? 'pending_payment_review';
    int step = 0;
    if (status == 'payment_confirmed') step = 1;
    if (status == 'processing') step = 2;
    if (status == 'ready_for_pickup' || status == 'out_for_delivery') step = 3;
    if (status == 'delivered') step = 4;

    return AppPage(
      title: 'تفاصيل الطلب',
      back: true,
      body: ListView(
        padding: const EdgeInsets.all(Gap.md),
        children: [
          AppCard(
            child: Column(
              children: [
                OrderTimeline(
                  current: step,
                  cancelled: status == 'cancelled',
                  steps: const [
                    TrackStep('تم الطلب'),
                    TrackStep('تأكيد الدفع'),
                    TrackStep('التجهيز'),
                    TrackStep('في الطريق'),
                    TrackStep('تم التسليم'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.lg),
          const SectionHeader('محتويات الطلب'),
          LiveQuery<List<Map<String, dynamic>>>(
            load: () => Backend.list(T.orderItems, filters: {'order_id': 'eq.${order['id']}'}),
            builder: (context, items) {
              return Column(
                children: items.map((item) => AppTile(
                  title: item['product_name'] ?? '',
                  subtitle: 'الكمية: ${item['quantity']}',
                  trailing: Text(money(item['subtotal_sdg'])),
                )).toList(),
              );
            },
          ),
          const SizedBox(height: Gap.lg),
          const SectionHeader('ملخص الدفع والتوصيل'),
          AppCard(
            child: Column(
              children: [
                InfoRow('الإجمالي', money(order['total_sdg']), strong: true),
                InfoRow('طريقة الدفع', order['payment_method'] == 'cod' ? 'عند الاستلام' : 'بنك الخرطوم'),
                InfoRow('طريقة الاستلام', order['delivery_method'] == 'pickup' ? 'من المحل' : 'توصيل لـ ${order['city']}'),
                if (order['admin_notes'] != null) ...[
                  const Divider(),
                  InfoRow('ملاحظات الإدارة', order['admin_notes']),
                ],
              ],
            ),
          ),
          const SizedBox(height: 48),
        ],
      ),
    );
  }
}

// ============================================================================
// NOTIFICATIONS SCREEN
// ============================================================================

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'الإشعارات',
      actions: [
        AppButton('قراءة الكل', kind: ButtonKind.text, onPressed: () => Backend.markAllRead()),
      ],
      body: LiveQuery<List<Map<String, dynamic>>>(
        load: () => Backend.inbox(),
        empty: (rows) => rows.isEmpty,
        emptyText: 'لا توجد إشعارات حالياً',
        builder: (context, items) {
          return ListView.separated(
            padding: const EdgeInsets.all(Gap.md),
            itemCount: items.length,
            separatorBuilder: (_, _) => Gap.h12,
            itemBuilder: (context, index) {
              final n = items[index];
              return Appear(
                index: index,
                child: AppCard(
                  onTap: () => Backend.markRead(n['id']),
                  child: Row(
                    children: [
                      Icon(
                        Icons.notifications_active, 
                        color: n['read_at'] == null ? Theme.of(context).colorScheme.primary : Colors.grey
                      ),
                      Gap.w12,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(n['title'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
                            Text(n['body'] ?? ''),
                            Text(dateText(n['created_at']), style: const TextStyle(fontSize: 10, color: Colors.grey)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ============================================================================
// PROFILE SCREEN
// ============================================================================

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: Backend.fullName);
    _phoneController = TextEditingController(text: Backend.phone);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'حسابي',
      body: ListView(
        padding: const EdgeInsets.all(Gap.md),
        children: [
          ProfileHeader(
            name: Backend.fullName,
            subtitle: Backend.phone,
          ),
          const SizedBox(height: Gap.lg),
          AppField(label: 'الاسم الكامل', controller: _nameController, icon: Icons.person),
          const SizedBox(height: Gap.md),
          AppField(label: 'رقم الهاتف', controller: _phoneController, icon: Icons.phone),
          const SizedBox(height: Gap.lg),
          AppButton(
            'تحديث الملف الشخصي',
            onPressed: () async {
              setState(() => _busy = true);
              try {
                await Backend.updateProfile({
                  'full_name': _nameController.text.trim(),
                  'phone': _phoneController.text.trim(),
                });
                Backend.toast('تم تحديث البيانات بنجاح');
              } catch (e) {
                Backend.toast('فشل تحديث البيانات');
              } finally {
                if (mounted) setState(() => _busy = false);
              }
            },
            busy: _busy,
          ),
          const SizedBox(height: Gap.xl),
          SettingsGroup(
            title: 'الإعدادات',
            children: [
              SettingsTile(
                title: 'تسجيل الخروج',
                icon: Icons.logout,
                danger: true,
                onTap: () => Backend.signOut(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// CUSTOM DMC COMPONENTS & HELPERS
// ============================================================================

class DmcProductCard extends StatelessWidget {
  final Map<String, dynamic> product;
  final double exchangeRate;
  final VoidCallback onTap;
  final VoidCallback? onAddToCart;

  const DmcProductCard({
    super.key,
    required this.product,
    required this.exchangeRate,
    required this.onTap,
    this.onAddToCart,
  });

  @override
  Widget build(BuildContext context) {
    final double usdPrice = (product['price_usd'] as num?)?.toDouble() ?? 0.0;
    final double sdgPrice = usdPrice * exchangeRate;
    final int stock = (product['stock_quantity'] as num?)?.toInt() ?? 0;
    final bool isOut = stock <= 0 || (product['is_active'] == false);

    return ProductCard(
      title: product['name'] ?? '',
      subtitle: '\$${usdPrice.toStringAsFixed(2)} USD',
      image: product['image_url'] ?? '',
      price: sdgPrice,
      badge: isOut ? 'نفذت الكمية' : (stock < 10 ? 'متبقي $stock' : null),
      soldOut: isOut,
      onTap: onTap,
      onAdd: isOut ? null : (onAddToCart ?? onTap),
    );
  }
}

class DmcOrderCard extends StatelessWidget {
  final Map<String, dynamic> order;
  final VoidCallback onTap;

  const DmcOrderCard({
    super.key,
    required this.order,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final orderNum = order['order_number'] ?? 'DMC-${order['id'].toString().substring(0, 6)}';
    final totalSdg = (order['total_sdg'] as num?)?.toDouble() ?? 0.0;
    final city = order['city'] ?? 'غير محدد';
    final deliveryMethod = order['delivery_method'] == 'delivery' ? 'توصيل إلى $city' : 'استلام من المحل';
    final createdAt = order['created_at'] != null ? dateText(order['created_at']) : '';

    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'طلب #$orderNum',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              DmcOrderStatusBadge(status: order['status'] ?? 'pending_payment_review'),
            ],
          ),
          const SizedBox(height: Gap.sm),
          InfoRow('طريقة الاستلام:', deliveryMethod),
          InfoRow('إجمالي المبلغ:', money(totalSdg), strong: true),
          if (createdAt.isNotEmpty) ...[
            const SizedBox(height: Gap.xs),
            Text(
              createdAt,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).textTheme.bodySmall?.color,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class DmcOrderStatusBadge extends StatelessWidget {
  final String status;

  const DmcOrderStatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    String text;
    Tone tone;

    switch (status) {
      case 'pending_payment_review':
        text = 'بانتظار مراجعة الدفع';
        tone = Tone.warning;
        break;
      case 'payment_confirmed':
        text = 'تم تأكيد الدفع';
        tone = Tone.success;
        break;
      case 'processing':
        text = 'قيد التجهيز';
        tone = Tone.info;
        break;
      case 'ready_for_pickup':
        text = 'جاهز للاستلام';
        tone = Tone.info;
        break;
      case 'out_for_delivery':
        text = 'في الطريق إليك';
        tone = Tone.warning;
        break;
      case 'delivered':
        text = 'تم التسليم';
        tone = Tone.success;
        break;
      case 'cancelled':
        text = 'ملغي';
        tone = Tone.danger;
        break;
      default:
        text = status;
        tone = Tone.neutral;
    }

    return StatusBadge(text, tone: tone);
  }
}

class UsdRateBadge extends StatelessWidget {
  final double rate;

  const UsdRateBadge({super.key, required this.rate});

  @override
  Widget build(BuildContext context) {
    return InfoBanner(
      '1 دولار أمريكي = ${money(rate)}',
      title: 'سعر الصرف المعتمد',
      tone: Tone.info,
    );
  }
}

Future<String?> pickAndUploadReceipt(ImageSource source) async {
  final ImagePicker picker = ImagePicker();
  final XFile? file = await picker.pickImage(
    source: source,
    imageQuality: 80,
    maxWidth: 1000,
  );
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  return await Backend.uploadFile(bytes, extension: 'jpg');
}
