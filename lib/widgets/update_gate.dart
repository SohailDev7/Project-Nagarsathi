import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/app_update.dart';
import 'update_dialog.dart';
import 'view_models/update_gate_view_model.dart';

/// Runs Shorebird patch checks and GitHub release checks once the app is up.
class UpdateGate extends StatelessWidget {
  const UpdateGate({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<UpdateGateViewModel>(
      create: (_) => UpdateGateViewModel()..start(),
      child: _UpdateGateView(navigatorKey: navigatorKey, child: child),
    );
  }
}

class _UpdateGateView extends StatefulWidget {
  const _UpdateGateView({required this.navigatorKey, required this.child});

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<_UpdateGateView> createState() => _UpdateGateViewState();
}

class _UpdateGateViewState extends State<_UpdateGateView>
    with WidgetsBindingObserver {
  UpdateGateViewModel? _viewModel;
  bool _dialogVisible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _viewModel = context.read<UpdateGateViewModel>()
      ..addListener(_onViewModelChanged);
  }

  @override
  void dispose() {
    _viewModel?.removeListener(_onViewModelChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _viewModel?.onResumed();
    }
  }

  void _onViewModelChanged() {
    final viewModel = _viewModel;
    if (viewModel == null) return;

    final notice = viewModel.takePatchNotice();
    if (notice != null) _showPatchNotice(notice);

    if (_dialogVisible) return;
    final update = viewModel.takePendingUpdate();
    if (update != null) {
      unawaited(_present(viewModel, update));
    }
  }

  Future<void> _present(UpdateGateViewModel viewModel, AppUpdate update) async {
    final context = widget.navigatorKey.currentContext;
    if (context == null || _dialogVisible) return;

    _dialogVisible = true;
    try {
      await showUpdateDialog(
        context: context,
        update: update,
        service: viewModel.service,
      );
    } finally {
      _dialogVisible = false;
    }
  }

  void _showPatchNotice(String message) {
    final context = widget.navigatorKey.currentContext;
    if (context == null) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
