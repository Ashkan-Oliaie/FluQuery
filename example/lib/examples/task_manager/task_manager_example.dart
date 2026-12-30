import 'package:fluquery_example/sdk_material.dart';
import 'package:fluquery/fluquery.dart';

import '../shared/shared.dart';
import 'task_service.dart';
import 'widgets/task_header.dart';
import 'widgets/task_filter_bar.dart';
import 'widgets/task_list.dart';
import 'widgets/add_task_fab.dart';
import 'widgets/stats_panel.dart';

class TaskManagerExample extends StatelessWidget {
  const TaskManagerExample({super.key});

  @override
  Widget build(BuildContext context) => ServiceScope(
        configure: (services) => services
          ..registerNamed<AnalyticsService>(
              kAnalytics, (_) => AnalyticsService())
          ..registerNamed<StatsService>(kStats, (_) => StatsService())
          ..registerNamed<UndoService>(kUndo, (_) => UndoService())
          ..registerNamed<TaskService>(kTaskService, (_) => TaskService(),
              lazy: false),
        loading:
            const Scaffold(body: Center(child: CircularProgressIndicator())),
        child: const _TaskManagerContent(),
      );
}

class _TaskManagerContent extends StatelessWidget {
  const _TaskManagerContent();

  @override
  Widget build(BuildContext context) {
    debugPrint('🔄 BUILD: _TaskManagerContent');

    final compact = MediaQuery.sizeOf(context).width < 900;
    return Scaffold(
      endDrawer:
          compact ? const Drawer(child: SafeArea(child: StatsPanel())) : null,
      body: GradientBackground(
        child: SafeArea(
          child: Row(
            children: [
              const Expanded(
                flex: 2,
                child: Column(
                  children: [
                    TaskHeader(),
                    TaskFilterBar(),
                    Expanded(child: TaskList()),
                  ],
                ),
              ),
              if (!compact) const StatsPanel(),
            ],
          ),
        ),
      ),
      floatingActionButton: const AddTaskFab(),
    );
  }
}
