import 'package:flutter/material.dart';

import '../services/drive_api.dart';
import '../services/google_auth.dart';
import '../services/library.dart';
import 'drive_tab.dart';
import 'library_tab.dart';
import 'link_dialog.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.auth,
    required this.api,
    required this.library,
  });

  final GoogleAuth auth;
  final DriveApi api;
  final Library library;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  static const _tabs = [
    (Icons.video_library_outlined, Icons.video_library, 'My videos'),
    (Icons.cloud_outlined, Icons.cloud, 'Google Drive'),
  ];

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 700;
    void select(int i) => setState(() => _tab = i);

    final body = IndexedStack(
      index: _tab,
      children: [
        LibraryTab(
          library: widget.library,
          api: widget.api,
          onBrowse: () => select(1),
        ),
        DriveTab(
          auth: widget.auth,
          api: widget.api,
          library: widget.library,
          visible: _tab == 1,
        ),
      ],
    );

    return Scaffold(
      body: SafeArea(
        child: wide
            ? Row(
                children: [
                  NavigationRail(
                    selectedIndex: _tab,
                    onDestinationSelected: select,
                    labelType: NavigationRailLabelType.all,
                    destinations: [
                      for (final (icon, selected, label) in _tabs)
                        NavigationRailDestination(
                          icon: Icon(icon),
                          selectedIcon: Icon(selected),
                          label: Text(label),
                        ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: body),
                ],
              )
            : body,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showLinkDialog(context, widget.api, widget.library),
        icon: const Icon(Icons.add_link),
        label: const Text('Paste link'),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: select,
              destinations: [
                for (final (icon, selected, label) in _tabs)
                  NavigationDestination(
                    icon: Icon(icon),
                    selectedIcon: Icon(selected),
                    label: label,
                  ),
              ],
            ),
    );
  }
}
