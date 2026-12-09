import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

/// Red pill shown on MDR/PHO report cards while a report has not been opened yet.
class AwaitingReviewChip extends StatelessWidget {
  final String label;

  const AwaitingReviewChip({super.key, this.label = 'NEW'});

  @override
  Widget build(BuildContext context) {
    const color = AppColors.primaryRed;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w700),
      ),
    );
  }
}
