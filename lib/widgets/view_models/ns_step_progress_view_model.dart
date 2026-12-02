/// Computes the animated fill fraction of the step meter.
class NsStepProgressViewModel {
  const NsStepProgressViewModel({required this.step, required this.total});

  final int step;
  final int total;

  double get startFraction => total <= 0 ? 0.0 : 1 / total;

  double get fraction => total <= 0
      ? 0.0
      : ((step + 1) / total).clamp(0.0, 1.0);
}
