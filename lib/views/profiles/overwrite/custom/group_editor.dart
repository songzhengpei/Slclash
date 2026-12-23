part of 'groups.dart';

class _EditProxyGroupView extends ConsumerStatefulWidget {
  const _EditProxyGroupView();

  @override
  ConsumerState createState() => _EditProxyGroupViewState();
}

class _EditProxyGroupViewState extends ConsumerState<_EditProxyGroupView> {
  Future<void> _showTypeOptions(GroupType type) async {
    final value = await globalState.showCommonDialog<GroupType>(
      child: OptionsDialog<GroupType>(
        title: context.appLocalizations.proxyType,
        options: GroupType.values,
        textBuilder: (item) => item.name,
        value: type,
      ),
    );
    if (value == null) {
      return;
    }
    ref
        .read(proxyGroupProvider.notifier)
        .update((state) => state.copyWith(type: value));
  }

  Future<void> _showIconEdit(String? icon) async {
    final value = await Navigator.of(
      context,
    ).push<String>(PagedSheetRoute(builder: (context) => IconEditView(icon)));
    if (value == null) {
      return;
    }
    ref
        .read(proxyGroupProvider.notifier)
        .update((state) => state.copyWith(icon: value));
  }

  Widget _buildItem({
    required Widget title,
    Widget? trailing,
    final VoidCallback? onPressed,
    bool invalid = false,
  }) {
    return OverwriteListItem(
      invalid: invalid,
      onPressed: onPressed,
      title: title,
      trailing: trailing,
    );
  }

  void _handleToProxiesView() {
    Navigator.of(
      context,
    ).push(PagedSheetRoute(builder: (context) => const EditProxiesView()));
  }

  void _handleToProvidersView() {
    Navigator.of(context).push(
      PagedSheetRoute(builder: (context) => const EditProxyProvidersView()),
    );
  }

  Widget _buildProvidersItem(bool includeAllProviders, List<String> use) {
    final appLocalizations = context.appLocalizations;
    final profileId = ProfileIdProvider.of(context)!.profileId;
    return Consumer(
      builder: (_, ref, _) {
        final invalid = !ref.watch(
          customOverwriteUseIsValidProvider(profileId, use),
        );
        return _buildItem(
          invalid: invalid,
          title: Text(appLocalizations.selectProxyProviders),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 2,
            children: [
              invalid
                  ? InfoMessageButton(
                      message: appLocalizations.proxyProviderDetectedAbnormal,
                    )
                  : (!includeAllProviders
                        ? _NumberCard(number: use.length)
                        : const OverwriteCheck()),
              const SlIcon(SurgeIcons.forward),
            ],
          ),
          onPressed: _handleToProvidersView,
        );
      },
    );
  }

  Widget _buildFilterItem(String? filter) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.proxyFilter),
      trailing: SurgeInlineTextFormField(
        initialValue: filter,
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(filter: value));
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildMaxFailedTimesItem(int? maxFailedTimes) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.maxFailedTimes),
      trailing: SurgeInlineTextFormField(
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        initialValue: maxFailedTimes?.toString(),
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update(
                (state) => state.copyWith(maxFailedTimes: int.tryParse(value)),
              );
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildUrlItem(String? url) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.testUrl),
      trailing: SurgeInlineTextFormField(
        keyboardType: TextInputType.url,
        initialValue: url,
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(url: value));
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildIntervalItem(int? interval) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.testInterval),
      trailing: SurgeInlineTextFormField(
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        initialValue: interval?.toString(),
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(interval: int.tryParse(value)));
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildExcludeFilterItem(String? excludeFilter) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.excludeProxyFilter),
      trailing: SurgeInlineTextFormField(
        initialValue: excludeFilter,
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(excludeFilter: value));
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildExcludeTypeItem(String? type) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.excludeType),
      trailing: SurgeInlineTextFormField(
        initialValue: type,
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(excludeType: value));
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildExpectedStatusItem(String? expectedStatus) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.expectedStatus),
      trailing: SurgeInlineTextFormField(
        initialValue: expectedStatus,
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(expectedStatus: value));
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildProxiesItem(bool includeAllProxies, List<String> proxies) {
    final appLocalizations = context.appLocalizations;
    final profileId = ProfileIdProvider.of(context)!.profileId;
    return Consumer(
      builder: (_, ref, _) {
        final invalid = !ref.watch(
          customOverwriteProxiesIsValidProvider(profileId, proxies),
        );
        return _buildItem(
          invalid: invalid,
          title: Text(appLocalizations.selectProxies),
          trailing: Row(
            spacing: 2,
            mainAxisSize: MainAxisSize.min,
            children: [
              invalid
                  ? InfoMessageButton(
                      message: appLocalizations.proxyDetectedAbnormal,
                    )
                  : (!includeAllProxies
                        ? _NumberCard(number: proxies.length)
                        : const OverwriteCheck()),
              const SlIcon(SurgeIcons.forward),
            ],
          ),
          onPressed: _handleToProxiesView,
        );
      },
    );
  }

  Widget _direction(Widget value, IconData icon) {
    if (!OverwriteGlass.active(context)) return value;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: value),
        const SizedBox(width: 6),
        SlIcon(icon),
      ],
    );
  }

  Widget _buildTypeItem(GroupType type) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.proxyType),
      onPressed: () {
        _showTypeOptions(type);
      },
      trailing: _direction(Text(type.name), SurgeIcons.expand),
    );
  }

  Widget _buildIconItem(String? icon) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.icon),
      onPressed: () {
        _showIconEdit(icon);
      },
      trailing: _direction(
        TooltipText(
          text: Text(
            icon?.value ?? appLocalizations.optional,
            maxLines: 1,
            style: context.textTheme.bodyLarge?.copyWith(
              color: icon == null ? SurgeTheme.of(context).textSecondary : null,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        SurgeIcons.forward,
      ),
    );
  }

  Widget _buildNameItem(String name) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.name),
      trailing: SurgeInlineTextFormField(
        initialValue: name,
        keyboardType: TextInputType.name,
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(name: value));
        },
        onFieldSubmitted: (_) {
          _handleSave();
        },
        hintText: appLocalizations.inputProxyGroupName,
      ),
    );
  }

  Widget _buildHiddenItem(bool? hidden) {
    final appLocalizations = context.appLocalizations;
    void handleChangeHidden() {
      ref
          .read(proxyGroupProvider.notifier)
          .update((state) => state.copyWith(hidden: !(hidden ?? false)));
    }

    return _buildItem(
      title: Text(appLocalizations.hideFromList),
      onPressed: handleChangeHidden,
      trailing: SurgeSwitch(
        glass: OverwriteGlass.active(context),
        value: hidden ?? false,
        onChanged: (_) {
          handleChangeHidden();
        },
      ),
    );
  }

  Widget _buildLazyItem(bool? lazy) {
    final appLocalizations = context.appLocalizations;
    void handleChangeLazy() {
      ref
          .read(proxyGroupProvider.notifier)
          .update((state) => state.copyWith(lazy: !(lazy ?? false)));
    }

    return _buildItem(
      title: Text(appLocalizations.testWhenUsed),
      onPressed: handleChangeLazy,
      trailing: SurgeSwitch(
        glass: OverwriteGlass.active(context),
        value: lazy ?? false,
        onChanged: (_) {
          handleChangeLazy();
        },
      ),
    );
  }

  Widget _buildDisableUDPItem(bool? disableUDP) {
    final appLocalizations = context.appLocalizations;
    void handleChangeDisableUDP() {
      ref
          .read(proxyGroupProvider.notifier)
          .update(
            (state) => state.copyWith(disableUDP: !(disableUDP ?? false)),
          );
    }

    return _buildItem(
      title: Text(appLocalizations.disableUDP),
      onPressed: handleChangeDisableUDP,
      trailing: SurgeSwitch(
        glass: OverwriteGlass.active(context),
        value: disableUDP ?? false,
        onChanged: (_) {
          handleChangeDisableUDP();
        },
      ),
    );
  }

  Future<void> _handleDelete(int profileId, int id) async {
    final groups = proxyGroupsProvider(profileId);
    final original = ref
        .read(groups)
        .value
        ?.where((g) => g.id == id)
        .firstOrNull;
    if (original == null) return;
    final res = await globalState.showMessage(
      danger: true,
      confirmText: context.appLocalizations.delete,
      message: TextSpan(text: context.appLocalizations.confirmDeleteProxyGroup),
    );
    if (res == true &&
        mounted &&
        ProfileIdProvider.of(context)?.profileId == profileId &&
        ref.read(groups).value?.where((g) => g.id == id).firstOrNull ==
            original) {
      ref.read(groups.notifier).del(original.name);
      context.safeNestedPop();
    }
  }

  Future<void> _handleSave() async {
    if (_handleSaveProxyGroup(context, ref)) {
      context.safeNestedPop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final isBottomSheet =
        SheetProvider.of(context)?.type == SheetType.bottomSheet;
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final proxyGroup = ref.watch(proxyGroupProvider);
    final height = isBottomSheet
        ? globalState.container.read(viewSizeProvider).height * 0.65
        : double.maxFinite;
    return AdaptiveSheetScaffold(
      nestedGlassClose: OverwriteGlass.of(context)?.close,
      materialPreview: OverwriteGlass.active(context),
      sheetTransparentToolBar: !OverwriteGlass.active(context),
      appBarActions: [
        SlAppBarIconAction(
          icon: SurgeIcons.confirm,
          tooltip: appLocalizations.confirm,
          onPressed: _handleSave,
        ),
      ],
      body: SizedBox(
        height: height,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
            bottom: 20,
            top: OverwriteGlass.top(context, context.sheetTopPadding),
          ),
          children: [
            overwriteSection(
              context,
              title: appLocalizations.general,
              items: [
                _buildNameItem(proxyGroup.name),
                _buildTypeItem(proxyGroup.type),
                _buildIconItem(proxyGroup.icon),
                _buildHiddenItem(proxyGroup.hidden),
                _buildDisableUDPItem(proxyGroup.disableUDP),
              ],
            ),
            overwriteSection(
              context,
              title: appLocalizations.proxies,
              items: [
                _buildProxiesItem(
                  proxyGroup.includeAllProxies ?? false,
                  proxyGroup.proxies ?? [],
                ),
                _buildProvidersItem(
                  proxyGroup.includeAllProviders ?? false,
                  proxyGroup.use ?? [],
                ),
                _buildFilterItem(proxyGroup.filter),
                _buildExcludeFilterItem(proxyGroup.excludeFilter),
                _buildExcludeTypeItem(proxyGroup.excludeType),
                _buildExpectedStatusItem(proxyGroup.expectedStatus),
              ],
            ),
            overwriteSection(
              context,
              title: appLocalizations.other,
              items: [
                _buildUrlItem(proxyGroup.url),
                _buildMaxFailedTimesItem(proxyGroup.maxFailedTimes),
                _buildLazyItem(proxyGroup.lazy),
                _buildIntervalItem(proxyGroup.interval),
              ],
            ),
            overwriteSection(
              context,
              title: appLocalizations.action,
              items: [
                if (proxyGroup.id != -1)
                  _buildItem(
                    title: Text(
                      appLocalizations.delete,
                      style: context.textTheme.bodyLarge?.copyWith(
                        color: SurgeTheme.of(context).red,
                      ),
                    ),
                    onPressed: () {
                      _handleDelete(profileId, proxyGroup.id);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
      title: proxyGroup.id == -1
          ? appLocalizations.addProxyGroup
          : appLocalizations.editProxyGroup,
    );
  }
}

class _NumberCard extends StatelessWidget {
  final int number;

  const _NumberCard({required this.number});

  @override
  Widget build(BuildContext context) {
    return OverwriteCountPill(value: number);
  }
}
