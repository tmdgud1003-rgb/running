import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

class MainTabScreen extends StatelessWidget {
  final StatefulNavigationShell navigationShell;
  const MainTabScreen({super.key, required this.navigationShell});

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: navigationShell);
  }
}
