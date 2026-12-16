import 'package:flutter/foundation.dart';

const bool proxyPolishEnabled =
    kProfileMode && bool.fromEnvironment('SLCLASH_R28');

const bool proxyHierarchyEnabled =
    kProfileMode && bool.fromEnvironment('SLCLASH_R29');

const bool proxyDetailEnabled =
    kProfileMode && bool.fromEnvironment('SLCLASH_R30');

const bool proxyDensityEnabled =
    kProfileMode && bool.fromEnvironment('SLCLASH_R31');

const bool proxyRefinementEnabled =
    kProfileMode && bool.fromEnvironment('SLCLASH_R32');

const bool proxyToolbarEnabled =
    kProfileMode && bool.fromEnvironment('SLCLASH_R33');

const bool proxySheetsEnabled =
    kProfileMode && bool.fromEnvironment('SLCLASH_R34');
