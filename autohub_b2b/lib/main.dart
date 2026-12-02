import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:auto_updater/auto_updater.dart';
import 'package:autohub_b2b/blocs/auth/auth_bloc.dart';
import 'package:autohub_b2b/blocs/auth/auth_event.dart';
import 'package:autohub_b2b/blocs/auth/auth_state.dart';
import 'package:autohub_b2b/models/user_model.dart';
import 'package:autohub_b2b/blocs/warehouse/warehouse_bloc.dart';
import 'package:autohub_b2b/blocs/dashboard/dashboard_bloc.dart';
import 'package:autohub_b2b/services/database/database.dart';
import 'package:autohub_b2b/utils/auth_navigation.dart';
import 'package:autohub_b2b/utils/auth_guard.dart';
import 'package:autohub_b2b/core/app_navigator_key.dart';
import 'package:autohub_b2b/screens/dashboard/dashboard_screen.dart';
import 'package:autohub_b2b/screens/warehouse/warehouse_screen.dart';
import 'package:autohub_b2b/screens/warehouse/incoming_list_screen.dart';
import 'package:autohub_b2b/screens/warehouse/warehouse_location_screen.dart';
import 'package:autohub_b2b/screens/warehouse/warehouses_screen.dart';
import 'package:autohub_b2b/screens/warehouse/warehouse_transfers_screen.dart';
import 'package:autohub_b2b/screens/warehouse/donors_screen.dart';
import 'package:autohub_b2b/screens/warehouse/find_part_screen.dart';
import 'package:autohub_b2b/screens/sales/sales_screen.dart';
import 'package:autohub_b2b/screens/crm/crm_screen.dart';
import 'package:autohub_b2b/screens/analytics/analytics_screen.dart';
import 'package:autohub_b2b/screens/whatsapp/whatsapp_screen.dart';
import 'package:autohub_b2b/screens/vehicles/vehicles_screen.dart';
import 'package:autohub_b2b/screens/settings/work_catalog_screen.dart';
import 'package:autohub_b2b/screens/profile/profile_screen.dart';
import 'package:autohub_b2b/screens/settings/settings_screen.dart';
import 'package:autohub_b2b/screens/schedule/schedule_screen.dart';
import 'package:autohub_b2b/screens/payroll/payroll_screen.dart';
import 'package:autohub_b2b/core/theme.dart';
import 'package:autohub_b2b/services/auth/secure_storage_service.dart';
import 'package:autohub_b2b/screens/onboarding/onboarding_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:autohub_b2b/services/service_locator.dart';
import 'package:autohub_b2b/widgets/offline_banner.dart';
import 'package:autohub_b2b/widgets/shell_actions.dart';
import 'package:autohub_b2b/widgets/unauthorized_placeholder.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Автообновление (только Windows, WinSparkle)
  if (Platform.isWindows) {
    const feedUrl =
        'https://raw.githubusercontent.com/yeracode11/PartsHub-Pro/main/appcast.xml';
    await autoUpdater.setFeedURL(feedUrl);
    await autoUpdater.setScheduledCheckInterval(3600); // раз в час
    unawaited(autoUpdater.checkForUpdates());
  }

  // Инициализация базы данных и сервисов
  final database = AppDatabase();
  await ServiceLocator().init(database);

  // Фоновая синхронизация при старте (если онлайн)
  unawaited(ServiceLocator().syncService.syncAll());

  runApp(AutoHubApp(database: database));
}

class AutoHubApp extends StatelessWidget {
  final AppDatabase database;

  const AutoHubApp({super.key, required this.database});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (context) => AuthBloc()..add(AuthCheckRequested()),
        ),
        BlocProvider(create: (context) => WarehouseBloc(database: database)),
        BlocProvider(create: (context) => DashboardBloc()),
      ],
      child: MaterialApp(
        navigatorKey: rootNavigatorKey,
        title: 'Vinly Business',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        builder: (context, child) {
          return child!;
        },
        home: const AuthWrapper(),
      ),
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool _loading = true;
  bool _showOnboarding = false;

  @override
  void initState() {
    super.initState();
    _checkOnboarding();
  }

  Future<void> _checkOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    final completed = prefs.getBool('onboarding_completed') ?? false;
    if (mounted) {
      setState(() {
        _showOnboarding = !completed;
        _loading = false;
      });
    }
  }

  void _onOnboardingComplete() {
    setState(() => _showOnboarding = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_showOnboarding) {
      return OnboardingScreen(onComplete: _onOnboardingComplete);
    }

    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, state) {
        if (state is AuthInitial || state is AuthLoading) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        // После проверки токена: всегда главный экран. Гость видит все разделы;
        // действия — только после входа (оверлей / запрос авторизации).
        return const MainScreen();
      },
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

/// Раздел WhatsApp включается флагом сборки `--dart-define=WHATSAPP_ENABLED=true`.
const bool _whatsAppEnabled = bool.fromEnvironment('WHATSAPP_ENABLED');

class _MainScreenState extends State<MainScreen> {
  int _selectedIndex = 0;
  bool _warehouseMenuExpanded = false;
  int?
  _warehouseSubMenuIndex; // null = закрыто, 0 = Товары, 1 = Оприходование, 2 = Расположение, 3 = Склады, 4 = Перемещения, 5 = Доноры (авторазбор)
  String? _userRole; // Роль текущего пользователя
  // Кнопки текущего раздела для AppBar оболочки на телефоне (см. ShellActions).
  final _shellActions = ValueNotifier<List<Widget>>(const []);

  final List<Widget> _screens = [
    const DashboardScreen(),
    const WarehouseScreen(),
    const SalesScreen(),
    const CrmScreen(),
    const VehiclesScreen(),
    const AnalyticsScreen(),
    const WhatsAppScreen(),
    const SettingsScreen(),
    const ScheduleScreen(),
    const PayrollScreen(),
    const WorkCatalogScreen(embedded: true), // 10 — Услуги
  ];

  @override
  void dispose() {
    _shellActions.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadUserRole();
  }

  // Загрузка роли пользователя
  Future<void> _loadUserRole() async {
    final userData = await SecureStorageService().getUserData();
    if (mounted && userData != null) {
      setState(() {
        _userRole = userData['role'] as String?;

        // Для кладовщика по умолчанию открываем Склад
        if (_userRole == 'UserRole.storekeeper' && _selectedIndex == 0) {
          _selectedIndex = 1; // Склад
          _warehouseSubMenuIndex = 0; // Товары
        }
        if (_userRole == 'UserRole.worker' && _selectedIndex == 0) {
          _selectedIndex = 9;
        }
        if (_userRole == 'UserRole.sto' && _selectedIndex == 0) {
          _selectedIndex = 8;
        }
      });
    }
  }

  /// Гость видит все пункты меню. Вошедший кладовщик — только склад и настройки.
  bool _canAccessSection(String section, AuthState authState) {
    // Модуль WhatsApp скрыт, пока не включён при сборке:
    // flutter run --release --dart-define=WHATSAPP_ENABLED=true
    if (section == 'whatsapp' && !_whatsAppEnabled) return false;

    if (authState is! AuthAuthenticated) return true;

    // Авторазбор продаёт запчасти, а не обслуживает машины: авто клиента живёт в CRM и в заказе.
    if (section == 'vehicles' &&
        authState.user.businessType == BusinessType.dismantler) {
      return false;
    }
    if (section == 'schedule' &&
        authState.user.businessType == BusinessType.dismantler) {
      return false;
    }
    if (section == 'payroll' &&
        authState.user.businessType == BusinessType.dismantler) {
      return false;
    }
    // Услуги (работы) — у автосервиса и мойки; авторазбор продаёт только запчасти.
    if (section == 'services' &&
        authState.user.businessType == BusinessType.dismantler) {
      return false;
    }

    if (_userRole == null) return true;

    if (_userRole == 'UserRole.storekeeper') {
      return section == 'warehouse' || section == 'settings';
    }

    if (_userRole == 'UserRole.worker') {
      return section == 'payroll';
    }

    if (_userRole == 'UserRole.sto') {
      return section == 'schedule' || section == 'services';
    }

    return true;
  }

  bool _isGuest(AuthState state) => state is! AuthAuthenticated;

  bool get _isDismantler {
    final state = context.read<AuthBloc>().state;
    return state is AuthAuthenticated &&
        state.user.businessType == BusinessType.dismantler;
  }

  void _openLogin(BuildContext context) {
    AuthNavigation.pushLoginOverlay(context);
  }

  // Экраны для подменю Склад
  Widget _getWarehouseScreen() {
    if (_warehouseSubMenuIndex == null) {
      return const WarehouseScreen(); // По умолчанию показываем Товары
    }
    switch (_warehouseSubMenuIndex) {
      case 0:
        return const WarehouseScreen(); // Товары
      case 1:
        return const IncomingListScreen(); // Оприходование
      case 2:
        return const WarehouseLocationScreen(); // Расположение
      case 3:
        return const WarehousesScreen(); // Склады
      case 4:
        return const WarehouseTransfersScreen(); // Перемещения
      case 5:
        return _isDismantler ? const DonorsScreen() : const WarehouseScreen();
      default:
        return const WarehouseScreen();
    }
  }

  // Заголовок AppBar в зависимости от выбранного раздела
  String _getAppBarTitle() {
    if (_selectedIndex == 1) {
      // Склад - показываем название подменю
      switch (_warehouseSubMenuIndex) {
        case 0:
          return 'Товары';
        case 1:
          return 'Оприходование';
        case 2:
          return 'Расположение';
        case 3:
          return 'Склады';
        case 4:
          return 'Перемещения';
        case 5:
          return 'Доноры';
        default:
          return 'Склад';
      }
    }

    // Другие разделы
    switch (_selectedIndex) {
      case 0:
        return 'Дашборд';
      case 2:
        return 'Продажи';
      case 3:
        return 'CRM';
      case 4:
        return 'Автомобили';
      case 5:
        return 'Аналитика';
      case 6:
        return 'WhatsApp';
      case 7:
        return 'Настройки';
      case 8:
        return 'Запись';
      case 9:
        return 'Зарплата';
      case 10:
        return 'Услуги';
      default:
        return 'Vinly Business';
    }
  }

  Widget _buildShellBody(AuthState authState) {
    if (_isGuest(authState) && _selectedIndex != 7) {
      return const Column(
        children: [
          OfflineBanner(),
          Expanded(
            child: UnauthorizedPlaceholder(
              message: 'Для доступа к разделам приложения войдите в систему.',
              isForbidden: false,
            ),
          ),
        ],
      );
    }

    final mainContent = _selectedIndex == 1
        ? _getWarehouseScreen()
        : _screens[_selectedIndex];
    return Column(
      children: [
        const OfflineBanner(),
        Expanded(
          child: ShellActionsScope(actions: _shellActions, child: mainContent),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthBloc>().state;

    return BlocListener<AuthBloc, AuthState>(
      listenWhen: (prev, curr) =>
          curr is AuthAuthenticated && prev is! AuthAuthenticated,
      listener: (context, state) {
        _loadUserRole();
      },
      child: Builder(
        builder: (context) {
          final isMobile = MediaQuery.of(context).size.width < 768;

          if (isMobile) {
            // Мобильная версия с Drawer и BottomNavigationBar
            return Scaffold(
              backgroundColor: AppTheme.backgroundColor,
              drawer: _buildDrawer(context, authState),
              appBar: AppBar(
                title: Text(_getAppBarTitle()),
                backgroundColor: AppTheme.surfaceColor,
                foregroundColor: AppTheme.textPrimary,
                elevation: 0,
                actions: [
                  ValueListenableBuilder<List<Widget>>(
                    valueListenable: _shellActions,
                    builder: (context, actions, _) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: actions,
                    ),
                  ),
                  if (_isGuest(authState))
                    IconButton(
                      icon: const Icon(Icons.login),
                      tooltip: 'Войти',
                      onPressed: () => _openLogin(context),
                    ),
                  const SizedBox(width: 4),
                ],
              ),
              body: _buildShellBody(authState),
              bottomNavigationBar: _buildBottomNavigationBar(authState),
            );
          } else {
            // Desktop версия с боковым меню
            return Scaffold(
              backgroundColor: AppTheme.backgroundColor,
              body: Row(
                children: [
                  // Боковое меню
                  Container(
                    width: 240,
                    decoration: const BoxDecoration(
                      color: AppTheme.surfaceColor,
                      border: Border(
                        right: BorderSide(
                          color: AppTheme.borderColor,
                          width: 1,
                        ),
                      ),
                    ),
                    child: Column(
                      children: [
                        // Логотип
                        Container(
                          padding: const EdgeInsets.all(24),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Image.asset(
                                          'assets/icons/vinly-logo.png',
                                          height: 26,
                                          fit: BoxFit.contain,
                                        ),
                                        const SizedBox(width: 6),
                                        const Text(
                                          'Business',
                                          style: TextStyle(
                                            fontSize: 21,
                                            fontWeight: FontWeight.bold,
                                            color: AppTheme.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      'B2B платформа',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),

                        // Навигационные элементы
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.all(12),
                            children: [
                              if (_canAccessSection('dashboard', authState))
                                _buildNavItem(
                                  icon: Icons.dashboard_outlined,
                                  selectedIcon: Icons.dashboard,
                                  label: 'Дашборд',
                                  index: 0,
                                ),
                              if (_canAccessSection('schedule', authState))
                                _buildNavItem(
                                  icon: Icons.calendar_today_outlined,
                                  selectedIcon: Icons.calendar_today,
                                  label: 'Запись',
                                  index: 8,
                                ),
                              if (_canAccessSection('warehouse', authState))
                                _buildWarehouseMenu(),
                              if (_canAccessSection('sales', authState))
                                _buildNavItem(
                                  icon: Icons.shopping_bag_outlined,
                                  selectedIcon: Icons.shopping_bag,
                                  label: 'Продажи',
                                  index: 2,
                                ),
                              if (_canAccessSection('crm', authState))
                                _buildNavItem(
                                  icon: Icons.people_outline,
                                  selectedIcon: Icons.people,
                                  label: 'CRM',
                                  index: 3,
                                ),
                              if (_canAccessSection('vehicles', authState))
                                _buildNavItem(
                                  icon: Icons.directions_car_outlined,
                                  selectedIcon: Icons.directions_car,
                                  label: 'Автомобили',
                                  index: 4,
                                ),
                              if (_canAccessSection('services', authState))
                                _buildNavItem(
                                  icon: Icons.handyman_outlined,
                                  selectedIcon: Icons.handyman,
                                  label: 'Услуги',
                                  index: 10,
                                ),
                              if (_canAccessSection('analytics', authState))
                                _buildNavItem(
                                  icon: Icons.analytics_outlined,
                                  selectedIcon: Icons.analytics,
                                  label: 'Аналитика',
                                  index: 5,
                                ),
                              if (_canAccessSection('whatsapp', authState))
                                _buildNavItem(
                                  icon: Icons.message_outlined,
                                  selectedIcon: Icons.message,
                                  label: 'WhatsApp',
                                  index: 6,
                                ),
                              const SizedBox(height: 12),
                              const Divider(),
                              const SizedBox(height: 12),
                              if (_canAccessSection('settings', authState))
                                _buildNavItem(
                                  icon: Icons.settings_outlined,
                                  selectedIcon: Icons.settings,
                                  label: 'Настройки',
                                  index: 7,
                                ),
                            ],
                          ),
                        ),

                        // Нижняя часть - профиль пользователя
                        Container(
                          padding: const EdgeInsets.all(16),
                          child: BlocBuilder<AuthBloc, AuthState>(
                            builder: (context, state) {
                              return FutureBuilder<Map<String, dynamic>?>(
                                future: SecureStorageService().getUserData(),
                                builder: (context, snapshot) {
                                  String userName = 'Пользователь';
                                  String userEmail = '';
                                  String? organizationName;

                                  if (state is AuthAuthenticated) {
                                    userName = state.user.name.isNotEmpty
                                        ? state.user.name
                                        : state.user.email.split('@')[0];
                                    userEmail = state.user.email;
                                  } else {
                                    userName = 'Гость';
                                    userEmail = 'Нажмите, чтобы войти';
                                  }

                                  if (snapshot.hasData &&
                                      snapshot.data?['organization'] != null) {
                                    organizationName =
                                        snapshot.data!['organization']['name']
                                            as String?;
                                  }

                                  return InkWell(
                                    onTap: () {
                                      if (state is AuthAuthenticated) {
                                        Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (context) =>
                                                const ProfileScreen(),
                                          ),
                                        );
                                      } else {
                                        AuthNavigation.pushLoginOverlay(
                                          context,
                                        );
                                      }
                                    },
                                    borderRadius: BorderRadius.circular(12),
                                    child: Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: AppTheme.primaryColor
                                            .withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: AppTheme.primaryColor
                                              .withValues(alpha: 0.2),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          CircleAvatar(
                                            radius: 20,
                                            backgroundColor:
                                                AppTheme.primaryColor,
                                            child: Text(
                                              state is AuthAuthenticated
                                                  ? (userName.isNotEmpty
                                                        ? userName[0]
                                                              .toUpperCase()
                                                        : 'U')
                                                  : '?',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  userName,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 14,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                if (state
                                                        is AuthAuthenticated &&
                                                    organizationName !=
                                                        null) ...[
                                                  Text(
                                                    organizationName,
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                      color: AppTheme
                                                          .textSecondary,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ] else ...[
                                                  Text(
                                                    userEmail,
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      color: AppTheme
                                                          .textSecondary,
                                                    ),
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          const Icon(
                                            Icons.chevron_right,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Основной контент
                  Expanded(child: _buildShellBody(authState)),
                ],
              ),
            );
          }
        },
      ),
    );
  }

  Widget _buildDrawer(BuildContext context, AuthState authState) {
    return Drawer(
      backgroundColor: AppTheme.surfaceColor,
      child: Column(
        children: [
          // Логотип
          Container(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Image.asset(
                            'assets/icons/vinly-logo.png',
                            height: 26,
                            fit: BoxFit.contain,
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'Business',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'B2B платформа',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // Навигационные элементы
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (_canAccessSection('dashboard', authState))
                  _buildDrawerNavItem(
                    icon: Icons.dashboard_outlined,
                    selectedIcon: Icons.dashboard,
                    label: 'Дашборд',
                    index: 0,
                    context: context,
                  ),
                if (_canAccessSection('schedule', authState))
                  _buildDrawerNavItem(
                    icon: Icons.calendar_today_outlined,
                    selectedIcon: Icons.calendar_today,
                    label: 'Запись',
                    index: 8,
                    context: context,
                  ),
                if (_canAccessSection('payroll', authState))
                  _buildDrawerNavItem(
                    icon: Icons.payments_outlined,
                    selectedIcon: Icons.payments,
                    label: 'Зарплата',
                    index: 9,
                    context: context,
                  ),
                if (_canAccessSection('warehouse', authState))
                  _buildDrawerWarehouseMenu(context),
                // Модуль "Найти запчасть"
                if (_canAccessSection('warehouse', authState))
                ListTile(
                  leading: const Icon(
                    Icons.qr_code_scanner,
                    color: AppTheme.primaryColor,
                  ),
                  title: const Text(
                    'Найти запчасть',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                  ),
                  onTap: () async {
                    if (!await ensureAuthenticated(context)) return;
                    if (!context.mounted) return;
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const FindPartScreen(),
                      ),
                    );
                  },
                ),
                if (_canAccessSection('sales', authState))
                  _buildDrawerNavItem(
                    icon: Icons.shopping_bag_outlined,
                    selectedIcon: Icons.shopping_bag,
                    label: 'Продажи',
                    index: 2,
                    context: context,
                  ),
                if (_canAccessSection('crm', authState))
                  _buildDrawerNavItem(
                    icon: Icons.people_outline,
                    selectedIcon: Icons.people,
                    label: 'CRM',
                    index: 3,
                    context: context,
                  ),
                if (_canAccessSection('vehicles', authState))
                  _buildDrawerNavItem(
                    icon: Icons.directions_car_outlined,
                    selectedIcon: Icons.directions_car,
                    label: 'Автомобили',
                    index: 4,
                    context: context,
                  ),
                if (_canAccessSection('services', authState))
                  _buildDrawerNavItem(
                    icon: Icons.handyman_outlined,
                    selectedIcon: Icons.handyman,
                    label: 'Услуги',
                    index: 10,
                    context: context,
                  ),
                if (_canAccessSection('analytics', authState))
                  _buildDrawerNavItem(
                    icon: Icons.analytics_outlined,
                    selectedIcon: Icons.analytics,
                    label: 'Аналитика',
                    index: 5,
                    context: context,
                  ),
                if (_canAccessSection('whatsapp', authState))
                  _buildDrawerNavItem(
                    icon: Icons.message_outlined,
                    selectedIcon: Icons.message,
                    label: 'WhatsApp',
                    index: 6,
                    context: context,
                  ),
                const SizedBox(height: 12),
                const Divider(),
                const SizedBox(height: 12),
                if (_canAccessSection('settings', authState))
                  _buildDrawerNavItem(
                    icon: Icons.settings_outlined,
                    selectedIcon: Icons.settings,
                    label: 'Настройки',
                    index: 7,
                    context: context,
                  ),
              ],
            ),
          ),

          // Профиль пользователя
          Container(
            padding: const EdgeInsets.all(16),
            child: BlocBuilder<AuthBloc, AuthState>(
              builder: (context, state) {
                return FutureBuilder<Map<String, dynamic>?>(
                  future: SecureStorageService().getUserData(),
                  builder: (context, snapshot) {
                    String userName = 'Пользователь';
                    String userEmail = '';
                    String? organizationName;

                    if (state is AuthAuthenticated) {
                      userName = state.user.name.isNotEmpty
                          ? state.user.name
                          : state.user.email.split('@')[0];
                      userEmail = state.user.email;
                    } else {
                      userName = 'Гость';
                      userEmail = 'Нажмите, чтобы войти';
                    }

                    if (snapshot.hasData &&
                        snapshot.data?['organization'] != null) {
                      organizationName =
                          snapshot.data!['organization']['name'] as String?;
                    }

                    return InkWell(
                      onTap: () {
                        Navigator.of(context).pop();
                        if (state is! AuthAuthenticated) {
                          _openLogin(context);
                        } else {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => const ProfileScreen(),
                            ),
                          );
                        }
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppTheme.primaryColor.withValues(alpha: 0.2),
                          ),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 20,
                              backgroundColor: AppTheme.primaryColor,
                              child: Text(
                                userName.isNotEmpty
                                    ? userName[0].toUpperCase()
                                    : 'U',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    userName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (organizationName != null) ...[
                                    Text(
                                      organizationName,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: AppTheme.textSecondary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ] else ...[
                                    Text(
                                      userEmail,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.textSecondary,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            Icon(
                              state is AuthAuthenticated
                                  ? Icons.chevron_right
                                  : Icons.login,
                              color: AppTheme.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNavigationBar(AuthState authState) {
    // Ежедневные разделы. Дашборд, CRM, аналитика и зарплата владельца — в меню.
    final allSections = [
      {
        'index': 8,
        'icon': Icons.calendar_today,
        'label': 'Запись',
        'section': 'schedule',
      },
      {
        'index': 2,
        'icon': Icons.shopping_bag,
        'label': 'Продажи',
        'section': 'sales',
      },
      {
        'index': 1,
        'icon': Icons.inventory_2,
        'label': 'Склад',
        'section': 'warehouse',
      },
      if (_userRole == 'UserRole.worker')
        {
          'index': 9,
          'icon': Icons.payments,
          'label': 'Зарплата',
          'section': 'payroll',
        },
    ];

    final mainSections = allSections
        .where(
          (section) =>
              _canAccessSection(section['section'] as String, authState),
        )
        .toList();

    // BottomNavigationBar требует минимум два пункта. У ролей с одним разделом
    // (СТО — только «Запись», мастер — только «Зарплата») панели нет, меню — через ☰.
    if (mainSections.length < 2) {
      return const SizedBox.shrink();
    }

    final selectedPos = mainSections.indexWhere(
      (section) => section['index'] == _selectedIndex,
    );
    final inBar = selectedPos >= 0;

    return BottomNavigationBar(
      currentIndex: inBar ? selectedPos : 0,
      type: BottomNavigationBarType.fixed,
      selectedItemColor: inBar
          ? AppTheme.primaryColor
          : AppTheme.textSecondary,
      unselectedItemColor: AppTheme.textSecondary,
      backgroundColor: AppTheme.surfaceColor,
      elevation: 8,
      onTap: (index) {
        setState(() {
          _selectedIndex = mainSections[index]['index'] as int;
          if (_selectedIndex == 1 && _warehouseSubMenuIndex == null) {
            _warehouseSubMenuIndex = 0;
          }
        });
      },
      items: mainSections.map((section) {
        return BottomNavigationBarItem(
          icon: Icon(section['icon'] as IconData),
          label: section['label'] as String,
        );
      }).toList(),
    );
  }

  Widget _buildDrawerNavItem({
    required IconData icon,
    required IconData selectedIcon,
    required String label,
    required int index,
    required BuildContext context,
  }) {
    final isSelected = _selectedIndex == index;

    return ListTile(
      leading: Icon(
        isSelected ? selectedIcon : icon,
        color: isSelected ? AppTheme.primaryColor : AppTheme.textSecondary,
      ),
      title: Text(
        label,
        style: TextStyle(
          color: isSelected ? AppTheme.primaryColor : AppTheme.textPrimary,
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
      selected: isSelected,
      selectedTileColor: AppTheme.primaryColor.withValues(alpha: 0.1),
      onTap: () {
        Navigator.of(context).pop();
        setState(() {
          _selectedIndex = index;
          if (index != 1) {
            _warehouseMenuExpanded = false;
            _warehouseSubMenuIndex = null;
          }
        });
      },
    );
  }

  Widget _buildDrawerWarehouseMenu(BuildContext context) {
    final isSelected = _selectedIndex == 1;

    return ExpansionTile(
      leading: Icon(
        isSelected ? Icons.inventory_2 : Icons.inventory_2_outlined,
        color: isSelected ? AppTheme.primaryColor : AppTheme.textSecondary,
      ),
      title: Text(
        'Склад',
        style: TextStyle(
          color: isSelected ? AppTheme.primaryColor : AppTheme.textPrimary,
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
      initiallyExpanded: _warehouseMenuExpanded && isSelected,
      onExpansionChanged: (expanded) {
        setState(() {
          _warehouseMenuExpanded = expanded;
          if (expanded) {
            _selectedIndex = 1;
            if (_warehouseSubMenuIndex == null) {
              _warehouseSubMenuIndex = 0;
            }
          }
        });
      },
      children: [
        _buildDrawerSubMenuItem(
          icon: Icons.inventory_2_outlined,
          label: 'Товары',
          subIndex: 0,
          context: context,
        ),
        _buildDrawerSubMenuItem(
          icon: Icons.receipt_long_outlined,
          label: 'Оприходование',
          subIndex: 1,
          context: context,
        ),
        _buildDrawerSubMenuItem(
          icon: Icons.location_on_outlined,
          label: 'Расположение',
          subIndex: 2,
          context: context,
        ),
        _buildDrawerSubMenuItem(
          icon: Icons.warehouse_outlined,
          label: 'Склады',
          subIndex: 3,
          context: context,
        ),
        _buildDrawerSubMenuItem(
          icon: Icons.swap_horiz,
          label: 'Перемещения',
          subIndex: 4,
          context: context,
        ),
        if (_isDismantler)
          _buildDrawerSubMenuItem(
            icon: Icons.directions_car_outlined,
            label: 'Доноры',
            subIndex: 5,
            context: context,
          ),
      ],
    );
  }

  Widget _buildDrawerSubMenuItem({
    required IconData icon,
    required String label,
    required int subIndex,
    required BuildContext context,
  }) {
    final isSelected =
        _selectedIndex == 1 && _warehouseSubMenuIndex == subIndex;

    return ListTile(
      leading: Icon(
        icon,
        color: isSelected ? AppTheme.primaryColor : AppTheme.textSecondary,
        size: 20,
      ),
      title: Text(
        label,
        style: TextStyle(
          color: isSelected ? AppTheme.primaryColor : AppTheme.textPrimary,
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
          fontSize: 14,
        ),
      ),
      selected: isSelected,
      selectedTileColor: AppTheme.primaryColor.withValues(alpha: 0.1),
      onTap: () {
        Navigator.of(context).pop();
        setState(() {
          _selectedIndex = 1;
          _warehouseSubMenuIndex = subIndex;
        });
      },
    );
  }

  Widget _buildWarehouseMenu() {
    final isSelected = _selectedIndex == 1;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                setState(() {
                  if (_selectedIndex == 1) {
                    // Если уже выбран Склад, просто открываем/закрываем подменю
                    _warehouseMenuExpanded = !_warehouseMenuExpanded;
                    if (!_warehouseMenuExpanded) {
                      _warehouseSubMenuIndex = null;
                    } else if (_warehouseSubMenuIndex == null) {
                      _warehouseSubMenuIndex = 0; // По умолчанию Товары
                    }
                  } else {
                    // Если Склад не выбран, открываем его и подменю
                    _selectedIndex = 1;
                    _warehouseMenuExpanded = true;
                    _warehouseSubMenuIndex = 0; // По умолчанию Товары
                  }
                });
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppTheme.primaryColor.withValues(alpha: 0.1)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      isSelected
                          ? Icons.inventory_2
                          : Icons.inventory_2_outlined,
                      color: isSelected
                          ? AppTheme.primaryColor
                          : AppTheme.textSecondary,
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Склад',
                        style: TextStyle(
                          color: isSelected
                              ? AppTheme.primaryColor
                              : AppTheme.textPrimary,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.normal,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    Icon(
                      _warehouseMenuExpanded
                          ? Icons.expand_less
                          : Icons.expand_more,
                      color: isSelected
                          ? AppTheme.primaryColor
                          : AppTheme.textSecondary,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // Подменю
        if (_warehouseMenuExpanded && isSelected)
          Padding(
            padding: const EdgeInsets.only(left: 16, bottom: 4),
            child: Column(
              children: [
                _buildSubMenuItem(
                  icon: Icons.inventory_2_outlined,
                  label: 'Товары',
                  subIndex: 0,
                ),
                _buildSubMenuItem(
                  icon: Icons.receipt_long_outlined,
                  label: 'Оприходование',
                  subIndex: 1,
                ),
                _buildSubMenuItem(
                  icon: Icons.location_on_outlined,
                  label: 'Расположение',
                  subIndex: 2,
                ),
                _buildSubMenuItem(
                  icon: Icons.warehouse_outlined,
                  label: 'Склады',
                  subIndex: 3,
                ),
                _buildSubMenuItem(
                  icon: Icons.swap_horiz,
                  label: 'Перемещения',
                  subIndex: 4,
                ),
                if (_isDismantler)
                  _buildSubMenuItem(
                    icon: Icons.directions_car_outlined,
                    label: 'Доноры',
                    subIndex: 5,
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildSubMenuItem({
    required IconData icon,
    required String label,
    required int subIndex,
  }) {
    final isSelected =
        _selectedIndex == 1 && _warehouseSubMenuIndex == subIndex;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            setState(() {
              _selectedIndex = 1;
              _warehouseSubMenuIndex = subIndex;
            });
          },
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppTheme.primaryColor.withValues(alpha: 0.15)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: isSelected
                  ? Border.all(
                      color: AppTheme.primaryColor.withValues(alpha: 0.3),
                      width: 1,
                    )
                  : null,
            ),
            child: Row(
              children: [
                const SizedBox(width: 8),
                Icon(
                  icon,
                  color: isSelected
                      ? AppTheme.primaryColor
                      : AppTheme.textSecondary,
                  size: 18,
                ),
                const SizedBox(width: 12),
                Text(
                  label,
                  style: TextStyle(
                    color: isSelected
                        ? AppTheme.primaryColor
                        : AppTheme.textPrimary,
                    fontWeight: isSelected
                        ? FontWeight.w600
                        : FontWeight.normal,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required IconData icon,
    required IconData selectedIcon,
    required String label,
    required int index,
  }) {
    final isSelected = _selectedIndex == index;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            setState(() {
              _selectedIndex = index;
              if (index != 1) {
                _warehouseMenuExpanded = false;
                _warehouseSubMenuIndex = null;
              }
            });
          },
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppTheme.primaryColor.withValues(alpha: 0.1)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  isSelected ? selectedIcon : icon,
                  color: isSelected
                      ? AppTheme.primaryColor
                      : AppTheme.textSecondary,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Text(
                  label,
                  style: TextStyle(
                    color: isSelected
                        ? AppTheme.primaryColor
                        : AppTheme.textPrimary,
                    fontWeight: isSelected
                        ? FontWeight.w600
                        : FontWeight.normal,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
