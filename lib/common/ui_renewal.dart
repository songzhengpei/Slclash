import 'package:flutter/foundation.dart';

// Visual flags also apply to beta release builds. Experiment controls stay
// profile-only, even when beta receives the same set of UI defines.
const bool betaUiRelease =
    kReleaseMode && String.fromEnvironment('APP_ENV') == 'beta';
const bool uiRenewalEnabled = kProfileMode || betaUiRelease;

const bool useR54 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R54');
const bool useR53 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R53');
