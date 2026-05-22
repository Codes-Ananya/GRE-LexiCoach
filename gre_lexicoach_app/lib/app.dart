import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'core/constants/app_colors.dart';
import 'providers/user_word_provider.dart';
import 'screens/home/home_screen.dart';
import 'screens/add_words/add_words_screen.dart';
import 'screens/word_list/word_list_screen.dart';
import 'screens/stats/stats_screen.dart';
import 'screens/settings/settings_screen.dart';
import 'screens/word_challenge/word_challenge_screen.dart';

class GRELexiCoachApp extends StatelessWidget {
  const GRELexiCoachApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => UserWordProvider()..loadWords(),
        ),
      ],
      child: MaterialApp(
        title: 'GRE LexiCoach',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: AppColors.primary,
            brightness: Brightness.light,
          ),
          useMaterial3: true,
          fontFamily: 'Roboto',
        ),
        home: const MainNavigation(),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 6-tab navigation shell
// ---------------------------------------------------------------------------
// Tabs:  0 Home  |  1 Add  |  2 Explore  |  3 Words  |  4 Stats  |  5 Settings
// ---------------------------------------------------------------------------

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    // Screens are defined inline here.
    // Flutter's reconciliation algorithm matches each child by its type and
    // position in the list, so each screen's State (search query, scroll
    // position, etc.) is preserved across tab switches even though the widget
    // objects are recreated on every build — only the "config" changes, not
    // the underlying State object.
    final screens = [
      HomeScreen(
        onGoToAddWords: () => setState(() => _currentIndex = 1),
        onGoToWordList: () => setState(() => _currentIndex = 3),
      ),
      const AddWordsScreen(),
      const WordChallengeScreen(),
      const WordListScreen(),
      const StatsScreen(),
      const SettingsScreen(),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (i) => setState(() => _currentIndex = i),
        backgroundColor: Colors.white,
        indicatorColor: AppColors.primary.withValues(alpha: 0.12),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home, color: AppColors.primary),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.add_circle_outline),
            selectedIcon: Icon(Icons.add_circle, color: AppColors.primary),
            label: 'Add',
          ),
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore, color: Color(0xFF00695C)),
            label: 'Explore',
          ),
          NavigationDestination(
            icon: Icon(Icons.list_alt_outlined),
            selectedIcon: Icon(Icons.list_alt, color: AppColors.primary),
            label: 'Words',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart, color: AppColors.primary),
            label: 'Stats',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings, color: AppColors.primary),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
