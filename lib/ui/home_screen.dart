import 'package:flutter/material.dart';

import '../app.dart';
import 'downloads_tab.dart';
import 'learn_tab.dart';
import 'notes_tab.dart';
import 'review_tab.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.services});

  final Services services;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  static const _tabs = [
    (Icons.school_outlined, Icons.school, 'Learn'),
    (Icons.replay_outlined, Icons.replay, 'Review'),
    (Icons.edit_note_outlined, Icons.edit_note, 'Notes'),
    (Icons.download_outlined, Icons.download, 'Offline'),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.services.store,
    builder: (context, _) {
      final wide = MediaQuery.sizeOf(context).width >= 700;
      void select(int i) => setState(() => _tab = i);
      final due = widget.services.store.due.length;

      Widget icon(int i, IconData data) => i == 1 && due > 0
          ? Badge(label: Text('$due'), child: Icon(data))
          : Icon(data);

      final body = IndexedStack(
        index: _tab,
        children: [
          LearnTab(services: widget.services, onReview: () => select(1)),
          ReviewTab(services: widget.services),
          NotesTab(services: widget.services),
          DownloadsTab(services: widget.services),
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
                        for (final (i, t) in _tabs.indexed)
                          NavigationRailDestination(
                            icon: icon(i, t.$1),
                            selectedIcon: icon(i, t.$2),
                            label: Text(t.$3),
                          ),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: body),
                  ],
                )
              : body,
        ),
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: select,
                destinations: [
                  for (final (i, t) in _tabs.indexed)
                    NavigationDestination(
                      icon: icon(i, t.$1),
                      selectedIcon: icon(i, t.$2),
                      label: t.$3,
                    ),
                ],
              ),
      );
    },
  );
}
