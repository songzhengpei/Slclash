part of 'database.dart';

@DataClassName('RawProxyGroup')
@TableIndex(
  name: 'idx_profile_name_order',
  columns: {#profileId, #name, #order},
)
class ProxyGroups extends Table {
  @override
  String get tableName => 'proxy_groups';

  IntColumn get id => integer()();

  IntColumn get profileId => integer().nullable().references(
    Profiles,
    #id,
    onDelete: KeyAction.cascade,
  )();

  TextColumn get name => text()();

  TextColumn get type => text()();

  TextColumn get proxies =>
      text().map(const StringListConverter()).nullable()();

  TextColumn get use => text().map(const StringListConverter()).nullable()();

  TextColumn get url => text().nullable()();

  IntColumn get interval => integer().nullable()();

  IntColumn get timeout => integer().nullable()();

  IntColumn get maxFailedTimes => integer().nullable()();

  BoolColumn get lazy => boolean().nullable()();

  BoolColumn get disableUDP => boolean().nullable()();

  TextColumn get filter => text().nullable()();

  TextColumn get excludeFilter => text().nullable()();

  TextColumn get excludeType => text().nullable()();

  TextColumn get expectedStatus => text().nullable()();

  BoolColumn get includeAll => boolean().nullable()();

  BoolColumn get includeAllProxies => boolean().nullable()();

  BoolColumn get includeAllProviders => boolean().nullable()();

  BoolColumn get hidden => boolean().nullable()();

  TextColumn get icon => text().nullable()();

  TextColumn get order => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftAccessor(tables: [ProxyGroups])
class ProxyGroupsDao extends DatabaseAccessor<Database>
    with _$ProxyGroupsDaoMixin {
  ProxyGroupsDao(super.attachedDatabase);

  Selectable<ProxyGroup> queryAll() =>
      proxyGroups.select().map((item) => item.toProxyGroup());

  Selectable<ProxyGroup> query(int profileId) {
    final stmt = proxyGroups.select();
    stmt.where((row) => row.profileId.equals(profileId));
    stmt.orderBy([
      (t) => OrderingTerm(expression: t.order, nulls: NullsOrder.last),
    ]);
    return stmt.map((item) => item.toProxyGroup());
  }

  Selectable<int> count(int profileId) {
    final stmt = proxyGroups.select();
    stmt.where((row) => row.profileId.equals(profileId));
    stmt.orderBy([
      (t) => OrderingTerm(expression: t.order, nulls: NullsOrder.last),
    ]);
    return stmt.count;
  }

  Future<int> order(
    int profileId, {
    required ProxyGroup proxyGroup,
    required String order,
  }) async {
    // A drag can finish after the editor committed a rename.
    return (proxyGroups.update()..where(
      (row) => row.profileId.equals(profileId) & row.id.equals(proxyGroup.id),
    )).write(ProxyGroupsCompanion(order: Value(order)));
  }

  Future<bool> deleteGroup(int profileId, ProxyGroup original) {
    return transaction(() async {
      final groups = await query(profileId).get();
      final saved = groups.firstWhereOrNull((item) => item.id == original.id);
      if (saved != original) throw StateError('The group changed while editing');
      if (groups.any((group) =>
          group.id != original.id &&
          group.proxies?.contains(original.name) == true)) {
        return false;
      }
      final rules = await attachedDatabase.rulesDao
          .queryProfileCustomRules(profileId)
          .get();
      if (rules.any((rule) =>
          rule.ruleAction != RuleAction.SUB_RULE &&
          rule.ruleTarget == original.name)) {
        return false;
      }
      final count = await proxyGroups.deleteWhere((row) =>
          row.profileId.equals(profileId) & row.id.equals(original.id));
      if (count != 1) throw StateError('Could not delete group');
      return true;
    });
  }

  /// Null means the name is taken. Otherwise return the rule identities
  /// whose pending edit callbacks can no longer restore the old target.
  Future<Set<int>?> saveGroup(
    int profileId,
    ProxyGroup draft, {
    required ProxyGroup? original,
    List<ProxyGroup>? expectedGroups,
  }) {
    return transaction(() async {
      final profiles = attachedDatabase.profiles;
      final owner = await (profiles.select()
            ..where((row) => row.id.equals(profileId)))
          .getSingleOrNull();
      if (owner == null ||
          (draft.profileId != null && draft.profileId != profileId)) {
        throw StateError('The profile is no longer available');
      }
      final groups = await query(profileId).get();
      if (expectedGroups != null &&
          !const ListEquality<ProxyGroup>().equals(groups, expectedGroups)) {
        throw StateError('The group graph changed');
      }
      final saved = groups.firstWhereOrNull((item) => item.id == draft.id);
      if (original != saved) {
        throw StateError('The group changed while editing');
      }
      if (groups.any((item) => item.id != draft.id && item.name == draft.name)) {
        return null;
      }
      final changedRules = <int>{};
      if (saved != null && saved.name != draft.name) {
        if (groups.any((item) => item.id != saved.id && item.name == saved.name)) {
          throw StateError('Ambiguous group reference');
        }
        changedRules.addAll(await attachedDatabase.rulesDao.renameCustomRuleTarget(
          profileId,
          oldName: saved.name,
          newName: draft.name,
        ));
        await batch((b) {
          for (final group in groups) {
            final members = group.proxies;
            if (group.id == saved.id ||
                members == null ||
                !members.contains(saved.name)) {
              continue;
            }
            // Use the list converter. Replacing raw JSON would break escaped
            // names, including quotes and backslashes, or change a substring.
            b.update(
              proxyGroups,
              ProxyGroupsCompanion(proxies: Value([
                for (final member in members)
                  member == saved.name ? draft.name : member,
              ])),
              where: (row) =>
                  row.profileId.equals(profileId) & row.id.equals(group.id),
            );
          }
        });
      }
      final icon = draft.icon?.value;
      if (icon != null) await attachedDatabase.iconRecordsDao.put(icon);
      if (saved == null) {
        // Insert only. A colliding ID must never reassign another profile's row.
        final order = indexing.generateKeyBetween(null, groups.firstOrNull?.order);
        await into(proxyGroups).insert(draft.toCompanion(profileId, order));
      } else {
        final count = await (proxyGroups.update()..where(
          (row) => row.profileId.equals(profileId) & row.id.equals(saved.id),
        )).write(draft.copyWith(order: saved.order).toCompanion(profileId));
        if (count != 1) throw StateError('Could not update group');
      }
      return changedRules;
    });
  }

  void setAllWithBatch(
    int? profileId,
    Batch batch,
    Iterable<ProxyGroup> proxyGroups,
  ) async {
    final keys = indexing.generateNKeys(proxyGroups.length);
    this.proxyGroups.setAll(
      batch,
      proxyGroups.mapIndexed(
        (index, item) => item.toCompanion(profileId, keys[index]),
      ),
      deleteFilter: (row) => profileId == null
          ? const Constant(true)
          : row.profileId.equals(profileId),
      preDelete: true,
    );
  }
}

extension RawProxyGroupExt on RawProxyGroup {
  ProxyGroup toProxyGroup() {
    return ProxyGroup(
      profileId: profileId,
      id: id,
      name: name,
      type: GroupType.parse(type),
      proxies: proxies,
      use: use,
      url: url,
      interval: interval,
      timeout: timeout,
      maxFailedTimes: maxFailedTimes,
      lazy: lazy,
      disableUDP: disableUDP,
      filter: filter,
      excludeFilter: excludeFilter,
      excludeType: excludeType,
      expectedStatus: expectedStatus,
      includeAll: includeAll,
      includeAllProxies: includeAllProxies,
      includeAllProviders: includeAllProviders,
      hidden: hidden,
      icon: icon,
      order: order,
    );
  }
}

extension ProxyGroupsCompanionExt on ProxyGroup {
  ProxyGroupsCompanion toCompanion([int? profileId, String? order]) {
    return ProxyGroupsCompanion.insert(
      id: Value(id),
      profileId: Value(this.profileId ?? profileId),
      name: name,
      type: type.value,
      proxies: Value(proxies),
      use: Value(use),
      url: Value(url),
      interval: Value(interval),
      timeout: Value(timeout),
      maxFailedTimes: Value(maxFailedTimes),
      lazy: Value(lazy),
      disableUDP: Value(disableUDP),
      filter: Value(filter),
      excludeFilter: Value(excludeFilter),
      excludeType: Value(excludeType),
      expectedStatus: Value(expectedStatus),
      includeAll: Value(includeAll),
      includeAllProxies: Value(includeAllProxies),
      includeAllProviders: Value(includeAllProviders),
      hidden: Value(hidden),
      icon: Value(icon),
      order: Value(order ?? this.order),
    );
  }
}
