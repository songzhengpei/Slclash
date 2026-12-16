import 'package:fl_clash/common/ui_renewal.dart';

const bool proxyPolishEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R28');

const bool proxyHierarchyEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R29');

const bool proxyDetailEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R30');

const bool proxyDensityEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R31');

const bool proxyRefinementEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R32');

const bool proxyToolbarEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R33');

const bool proxySheetsEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R34');
