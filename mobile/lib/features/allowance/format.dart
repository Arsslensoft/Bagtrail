import 'package:flutter/painting.dart';
import 'package:intl/intl.dart';

import '../../ui/theme/tokens.dart';

/// `23 kg`, `5.6 kg`, in the phone's locale.
String formatKg(double kg) => '${(NumberFormat.decimalPattern()..maximumFractionDigits = 1).format(kg)} kg';

/// Bar colour for how full the allowance is.
Color loadTone(double ratio, AppColors c) => ratio > 1
    ? c.dangerSolid
    : ratio > 0.9
    ? c.warnSolid
    : c.accent;
