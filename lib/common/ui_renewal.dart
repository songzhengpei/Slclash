import 'package:flutter/foundation.dart';

// Visual eligibility is independent of update channels and diagnostics.
const _environment = String.fromEnvironment('APP_ENV');
const bool uiRenewalEnabled =
    kProfileMode ||
    (kReleaseMode && (_environment == 'beta' || _environment == 'stable'));

const bool useR54 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R54');
const bool useR53 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R53');
