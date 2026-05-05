import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import '../../styles/app_colors.dart';
import '../../services/auth_service.dart';
import '../../services/api_service.dart';
import '../../services/balance_service.dart';
import '../../services/driver_service.dart';
import '../../models/balance_models.dart';
import '../../widgets/safe_bottom_sheet.dart';
import '../../utils/safe_data.dart';
import '../auth/phone_auth_screen.dart';
import '../balance/balance_screen.dart';
import '../profile/personal_data_screen.dart';
import '../profile/tariffs_screen.dart';
import '../settings/options_screen.dart';
import '../support/support_main_screen.dart';
import '../diagnostics/diagnostics_screen.dart';
import '../photocontrol/photocontrol_screen.dart';
import '../streethail/street_hail_screen.dart';
import '../tips/useful_tips_screen.dart';
import '../navigation/online_navigation_screen.dart';
import '../../services/diagnostics_service.dart';
import '../../services/websocket_service.dart';
import '../../services/driver_status_service.dart';

class MainAppScreen extends StatefulWidget {
  const MainAppScreen({super.key});

  @override
  State<MainAppScreen> createState() => _MainAppScreenState();
}

class _MainAppScreenState extends State<MainAppScreen> {
  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        // Предотвращаем возврат на страницу авторизации
        return false;
      },
      child: Scaffold(body: const HomeScreen()),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  DateTime _selectedDate = DateTime.now();
  final WebSocketService _webSocketService = WebSocketService();
  int? _currentDriverId;
  int? _currentTaxiparkId;
  Map<String, dynamic>? _driverData;
  BalanceData? _balanceData;
  Map<String, dynamic>? _taxiparkData;
  String _selectedPaymentMethod = 'наличными';
  String _currentTariff = 'Эконом';
  bool _isLoading = true;
  int _diagnosticsIssuesCount = 0;
  bool _canGoOnline = false;

  @override
  void initState() {
    super.initState();
    _loadDriverData();
    _initializeWebSocket();
    _ensureOfflineStatus();
  }

  Future<void> _initializeWebSocket() async {
    try {
      final driverData = await AuthService.getCurrentDriver();
      if (driverData != null) {
        _currentDriverId = driverData['id'];
        _currentTaxiparkId = driverData['taxiparkId'];

        if (_currentDriverId != null && _currentTaxiparkId != null) {
          await _webSocketService.connect();
        }
      }
    } catch (e) {
      print('WebSocket initialization error: $e');
    }
  }

  Future<void> _ensureOfflineStatus() async {
    try {
      await DriverStatusService().goOffline();
      print('✅ Статус offline установлен на главной странице');
    } catch (e) {
      print('❌ Ошибка установки статуса offline: $e');
    }
  }

  Future<dynamic> _navigateToOfflinePage(Widget page) async {
    await DriverStatusService().goOffline();
    if (mounted) {
      return await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (context) => page));
    }
    return null;
  }

  Future<void> _loadDriverData() async {
    try {
      // Показываем полную информацию о API
      await ApiService.printApiInfo();

      // Получаем номер телефона из локальных данных для API запросов
      final localDriverData = await AuthService.getCurrentDriver();
      final phoneNumber = localDriverData?['phoneNumber'];

      if (phoneNumber != null) {
        // Сначала используем локальные данные для быстрого отображения
        if (mounted && localDriverData != null) {
          setState(() {
            _driverData = localDriverData;
          });
        }

        // Затем пытаемся загрузить актуальные данные с сервера
        try {
          final driverProfile = await DriverService().getDriverProfile(
            phoneNumber,
          );
          final taxiparkData = await DriverService().getDriverTaxipark(
            phoneNumber,
          );

          if (mounted && driverProfile != null) {
            setState(() {
              // Обновляем данные с сервера
              _driverData = {
                'id': SafeData.getInt(driverProfile, 'id'),
                'phoneNumber': SafeData.getString(driverProfile, 'phone_number'),
                'fullName': '${SafeData.getString(driverProfile, 'first_name')} ${SafeData.getString(driverProfile, 'last_name')}',
                'carModel': SafeData.getString(driverProfile, 'car_model'),
                'carNumber': SafeData.getString(driverProfile, 'car_number'),
                'carColor': SafeData.getString(driverProfile, 'car_color'),
                'carYear': SafeData.getString(driverProfile, 'car_year'),
                'carVin': SafeData.getString(driverProfile, 'car_vin'),
                'carBodyNumber': SafeData.getString(driverProfile, 'car_body_number'),
                'carSts': SafeData.getString(driverProfile, 'car_sts'),
                'callSign': SafeData.getString(driverProfile, 'call_sign'),
                'balance': SafeData.getDouble(driverProfile, 'balance'),
                'status': SafeData.getBool(driverProfile, 'is_active', defaultValue: true) ? 'active' : 'inactive',
                'blocked': false,
                'blockMessage': null,
                'taxiparkId': SafeData.getMap(driverProfile, 'taxipark')['id'],
                'taxiparkName': SafeData.getMap(driverProfile, 'taxipark')['name'],
              };
              _taxiparkData = taxiparkData;
              _currentTariff = SafeData.getString(driverProfile, 'tariff', defaultValue: 'Эконом');
              
              // Сохраняем актуальные данные в SharedPreferences
              SharedPreferences.getInstance().then((prefs) {
                prefs.setString('driver_data', jsonEncode(_driverData));
                print('✅ Данные водителя обновлены в SharedPreferences');
                
                // Если WebSocket еще не подключен, пробуем подключить сейчас
                if (!_webSocketService.isConnected) {
                  _webSocketService.connect();
                }
              });
            });
          }
        } catch (e) {
          print('❌ Ошибка загрузки данных с сервера: $e');
          // Если сервер недоступен, используем локальные данные
        }
      }

      // Загружаем баланс водителя
      await _loadBalance();

      // Загружаем данные диагностики
      await _loadDiagnosticsData();

      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    } catch (e) {
      print('❌ Ошибка загрузки данных: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadBalance() async {
    try {
      // Получаем номер телефона из текущих данных водителя
      final phoneNumber = _driverData?['phoneNumber'];
      if (phoneNumber != null) {
        final result = await BalanceService.instance.getDriverBalance(
          phoneNumber,
        );
        if (result['success'] && mounted) {
          setState(() {
            _balanceData = BalanceData.fromJson(result['data']);
          });
        }
      }
    } catch (e) {
      print('❌ Ошибка загрузки баланса: $e');
    }
  }

  Future<void> _loadDiagnosticsData() async {
    try {
      final diagnosticsData = await DiagnosticsService.instance
          .getDiagnosticsStatus(
            currentTariff: _currentTariff,
            currentBalance: _balanceData?.currentBalance,
          );
      if (mounted) {
        setState(() {
          _diagnosticsIssuesCount = DiagnosticsService.instance
              .getUnresolvedIssuesCount(diagnosticsData);
          _canGoOnline = diagnosticsData.hasAllRequirements;
        });
      }
    } catch (e) {
      print('❌ Ошибка загрузки диагностики: $e');
      if (mounted) {
        setState(() {
          _canGoOnline = false;
        });
      }
    }
  }

  Future<void> _refreshData() async {
    await _loadDriverData();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      body: RefreshIndicator(
        onRefresh: _refreshData,
        child: SafeArea(
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 20),
            child: Column(
              children: [
                _buildProfileSection(),
                _buildCalendarSection(),
                _buildEarningsSection(),
                _buildOnlineButton(),
                _buildMenuSections(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProfileSection() {
    if (_isLoading) {
      return Container(
        color: const Color(0xFFF8F8F8),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
        child: const Center(child: CircularProgressIndicator()),
      );
    }

    final driverName = _driverData?['fullName'] ?? 'Загрузка...';
    final carModel = _driverData?['carModel'] ?? 'Загрузка...';
    final carNumber = _driverData?['carNumber'] ?? 'Загрузка...';
    final taxiparkName = _driverData?['taxiparkName'] ?? 'Загрузка...';

    print('Driver data in UI: $_driverData');
    print('Driver name: $driverName');
    print('Car: $carModel, $carNumber');
    print('Taxipark: $taxiparkName');

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          // Профиль
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(
                  color: AppColors.primaryWithOpacity10,
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFF264b47), width: 2),
                ),
                child: Icon(
                  Icons.person,
                  color: const Color(0xFF264b47),
                  size: 35,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                driverName,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$carModel, $carNumber',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.primaryWithOpacity60,
                  fontWeight: FontWeight.w400,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                taxiparkName,
                style: const TextStyle(
                  fontSize: 13,
                  color: const Color(0xFF264b47),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const Spacer(),
          // Рейтинг
          Column(
            children: [
              const Text(
                '5.0',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Рейтинг',
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.black,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCalendarSection() {
    final weekStart = _selectedDate.subtract(
      Duration(days: _selectedDate.weekday - 1),
    );
    final weekDays = List.generate(
      7,
      (index) => weekStart.add(Duration(days: index)),
    );

    return Container(
      margin: const EdgeInsets.only(top: 1),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(color: AppColors.primaryWithOpacity30, width: 1),
          bottom: BorderSide(color: AppColors.primaryWithOpacity30, width: 1),
        ),
      ),
      child: Column(
        children: [
          // Навигация по неделям
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: AppColors.primaryWithOpacity30,
                  width: 1,
                ),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: () {
                    setState(() {
                      _selectedDate = _selectedDate.subtract(
                        const Duration(days: 7),
                      );
                    });
                  },
                  icon: const Icon(
                    Icons.chevron_left,
                    size: 24,
                    color: Color(0xFF666666),
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
                const Text(
                  'Сегодня',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.black,
                  ),
                ),
                IconButton(
                  onPressed: () {
                    setState(() {
                      _selectedDate = _selectedDate.add(
                        const Duration(days: 7),
                      );
                    });
                  },
                  icon: const Icon(
                    Icons.chevron_right,
                    size: 24,
                    color: Color(0xFF666666),
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
          // Дни недели
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: AppColors.primaryWithOpacity30,
                  width: 1,
                ),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: weekDays.map((day) {
                final isSelected =
                    day.day == DateTime.now().day &&
                    day.month == DateTime.now().month &&
                    day.year == DateTime.now().year;
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedDate = day;
                    });
                  },
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF264b47)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Center(
                      child: Text(
                        '${day.day}',
                        style: TextStyle(
                          color: isSelected ? Colors.white : Colors.black,
                          fontWeight: FontWeight.w500,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          // Заработок за день
          Container(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Column(
              children: [
                Text(
                  '${_balanceData?.currentBalance.toStringAsFixed(0) ?? '0'} сом',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: Colors.black,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_balanceData?.totalOrders ?? 0} заказов',
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.primaryWithOpacity60,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _balanceData?.totalOrders == 0
                      ? 'За этот период поездок не было'
                      : 'Всего заказов выполнено',
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.primaryWithOpacity60,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEarningsSection() {
    final weeklyEarnings = _balanceData?.weeklyEarnings ?? 0.0;

    return Container(
      color: Colors.white,
      margin: const EdgeInsets.only(top: 1),
      child: Column(
        children: [
          _buildEarningsRow(
            'По безналу',
            '${(weeklyEarnings * 0.6).toStringAsFixed(0)} сом',
          ),
          _buildEarningsRow(
            'Наличными',
            '${(weeklyEarnings * 0.4).toStringAsFixed(0)} сом',
          ),
          _buildEarningsRow(
            'Сервис (вычеты)',
            '${(weeklyEarnings * 0.05).toStringAsFixed(0)} сом (5%)',
          ),
          _buildEarningsRow(
            'Парк (вычеты)',
            '${(weeklyEarnings * (_taxiparkData?['commission'] ?? 0.1) / 100).toStringAsFixed(0)} сом (${(_taxiparkData?['commission'] ?? 10).toStringAsFixed(0)}%)',
          ),
        ],
      ),
    );
  }

  Widget _buildEarningsRow(String label, String value) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.primaryWithOpacity20, width: 0.5),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 16,
              color: Colors.black,
              fontWeight: FontWeight.w400,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 16,
              color: Colors.black,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuSections() {
    return Container(
      color: Colors.white,
      margin: const EdgeInsets.only(top: 1),
      child: Column(
        children: [
          Container(height: 8, color: AppColors.primaryWithOpacity05),
          _buildMenuRow(
            'Баланс',
            null,
            onTap: () async {
              final result = await _navigateToOfflinePage(
                const BalanceScreen(),
              );
              // Обновляем баланс после возврата со страницы баланса
              if (result == true) {
                await _loadBalance();
              }
            },
          ),
          _buildMenuRow(
            'Оплата',
            _selectedPaymentMethod,
            onTap: _showPaymentMethodBottomSheet,
          ),
          _buildMenuRow(
            'Личные данные о вас',
            null,
            onTap: () {
              _navigateToOfflinePage(const PersonalDataScreen());
            },
          ),
          Container(height: 8, color: AppColors.primaryWithOpacity05),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Тарифы и опции',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
            ),
          ),
          _buildMenuRow(
            'Тарифы',
            '${_currentTariff == 'Эконом' ? 1 : 0} из 6',
            onTap: () {
              _navigateToOfflinePage(const TariffsScreen());
            },
          ),
          _buildMenuRow(
            'Опции для тарифов',
            null,
            onTap: () {
              _navigateToOfflinePage(const OptionsScreen());
            },
          ),
          _buildMenuRow(
            'Поддержка',
            null,
            onTap: () {
              _navigateToOfflinePage(const SupportMainScreen());
            },
          ),
          _buildMenuRow(
            'Диагностика',
            _diagnosticsIssuesCount > 0 ? '$_diagnosticsIssuesCount' : null,
            onTap: () {
              Navigator.of(context)
                  .push(
                    MaterialPageRoute(
                      builder: (context) => DiagnosticsScreen(
                        currentTariff: _currentTariff,
                        currentBalance: _balanceData?.currentBalance,
                      ),
                    ),
                  )
                  .then((_) {
                    // Обновляем данные после возврата с экрана диагностики
                    _loadDiagnosticsData();
                  });
            },
          ),
          _buildMenuRow(
            'Фотоконтроль',
            null,
            onTap: () {
              _navigateToOfflinePage(const PhotocontrolScreen());
            },
          ),
          _buildMenuRow(
            'От борта',
            null,
            onTap: () {
              _navigateToOfflinePage(const StreetHailScreen());
            },
          ),
          _buildMenuRow(
            'Полезные советы',
            null,
            onTap: () {
              _navigateToOfflinePage(const UsefulTipsScreen());
            },
          ),
          _buildMenuRow('Выход из Eco Такси', null, onTap: _handleLogout),
        ],
      ),
    );
  }

  Widget _buildMenuRow(String title, String? subtitle, {VoidCallback? onTap}) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.primaryWithOpacity20, width: 0.5),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(
            children: [
              // Серая иконка слева
              Container(
                width: 30,
                height: 30,
                decoration: const BoxDecoration(
                  color: AppColors.primaryWithOpacity20,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.circle,
                  color: const Color(0xFF264b47),
                  size: 16,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        color: Colors.black,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const Spacer(),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 14,
                          color: title == 'Диагностика'
                              ? Colors.red
                              : const Color(0xFF666666),
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right,
                color: Color(0xFF999999),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleLogout() async {
    // Показываем диалог подтверждения
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Выход из аккаунта'),
        content: const Text('Вы уверены, что хотите выйти из аккаунта?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Выйти'),
          ),
        ],
      ),
    );

    if (shouldLogout == true) {
      // Показываем индикатор загрузки
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(child: CircularProgressIndicator()),
      );

      try {
        // Выполняем выход
        await AuthService.logout();

        // Закрываем диалог загрузки
        if (mounted) Navigator.of(context).pop();

        // Перенаправляем на экран авторизации
        if (mounted) {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (context) => const PhoneAuthScreen()),
            (route) => false,
          );
        }
      } catch (e) {
        // Закрываем диалог загрузки
        if (mounted) Navigator.of(context).pop();

        // Показываем ошибку
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Ошибка при выходе: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  void _showPaymentMethodBottomSheet() {
    SafeBottomSheet.show(
      context: context,
      children: [
        _buildPaymentOption('Оплата наличными', 'cash', true),
        _buildPaymentOption('Безналичная оплата', 'card', false),
        _buildPaymentOption('Наличными или картой', 'both', false),
      ],
    );
  }

  Widget _buildPaymentOption(String title, String value, bool isSelected) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.primaryWithOpacity20, width: 0.5),
        ),
      ),
      child: ListTile(
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w400,
            color: Colors.black,
          ),
        ),
        trailing: isSelected
            ? const Icon(Icons.check, color: Colors.black, size: 24)
            : null,
        onTap: () {
          if (value == 'cash') {
            setState(() {
              _selectedPaymentMethod = 'наличными';
            });
            Navigator.of(context).pop();
          } else {
            Navigator.of(context).pop();
            _showComingSoonAlert();
          }
        },
      ),
    );
  }

  void _showComingSoonAlert() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('В разработке'),
        content: const Text(
          'Эта функция пока недоступна и находится в разработке.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Widget _buildOnlineButton() {
    return Container(
      color: Colors.white,
      margin: const EdgeInsets.only(top: 1),
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              onPressed: _canGoOnline
                  ? () async {
                      await DriverStatusService().goOnline();
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const OnlineNavigationScreen(),
                        ),
                      );
                    }
                  : () {
                      // Навигация на страницу диагностики
                      Navigator.of(context)
                          .push(
                            MaterialPageRoute(
                              builder: (context) => DiagnosticsScreen(
                                currentTariff: _currentTariff,
                                currentBalance: _balanceData?.currentBalance,
                              ),
                            ),
                          )
                          .then((_) {
                            // Обновляем данные после возврата с экрана диагностики
                            _loadDiagnosticsData();
                          });
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: _canGoOnline
                    ? const Color(0xFF264b47)
                    : const Color(0xFF666666),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                elevation: 0,
              ),
              child: Text(
                'На линию',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          if (!_canGoOnline) ...[
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () {
                Navigator.of(context)
                    .push(
                      MaterialPageRoute(
                        builder: (context) => DiagnosticsScreen(
                          currentTariff: _currentTariff,
                          currentBalance: _balanceData?.currentBalance,
                        ),
                      ),
                    )
                    .then((_) {
                      _loadDiagnosticsData();
                    });
              },
              child: Text(
                'Выполните все требования. Для подробностей перейдите на страницу Диагностика',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.red,
                  fontWeight: FontWeight.w400,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ],
      ),
    );
  }

}
