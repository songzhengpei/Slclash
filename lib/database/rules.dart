part of 'database.dart';

@DataClassName('RawRule')
@TableIndex(name: 'idx_rule_target', columns: {#ruleTarget})
class Rules extends Table {
  @override
  String get tableName => 'rules';

  IntColumn get id => integer()();

  TextColumn get ruleAction => textEnum<RuleAction>()();

  TextColumn get content => text().nullable()();

  TextColumn get ruleTarget => text().nullable()();

  TextColumn get ruleProvider => text().nullable()();

  TextColumn get subRule => text().nullable()();

  BoolColumn get noResolve => boolean().withDefault(const Constant(false))();

  BoolColumn get src => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftAccessor(tables: [Rules, ProfileRuleLinks])
class RulesDao extends DatabaseAccessor<Database> with _$RulesDaoMixin {
  RulesDao(super.attachedDatabase);

  Selectable<Rule> queryGlobalAddedRules() {
    return _query();
  }

  Selectable<Rule> queryProfileAddedRules(int profileId) {
    return _query(profileId: profileId, scene: RuleScene.added);
  }

  Selectable<Rule> queryProfileDisabledRules(int profileId) {
    return _query(profileId: profileId, scene: RuleScene.disabled);
  }

  Selectable<Rule> queryProfileCustomRules(int profileId) {
    return _query(profileId: profileId, scene: RuleScene.custom);
  }

  Selectable<int> profileCustomRulesCount(int profileId) {
    final query = _getSelectStatement(
      profileId: profileId,
      scene: RuleScene.custom,
    );
    return query.count;
  }

  Selectable<Rule> queryAddedRules(int profileId) {
    final disabledIdsQuery = selectOnly(profileRuleLinks)
      ..addColumns([profileRuleLinks.ruleId])
      ..where(
        profileRuleLinks.profileId.equals(profileId) &
            profileRuleLinks.scene.equalsValue(RuleScene.disabled),
      );

    final query = select(rules).join([
      innerJoin(profileRuleLinks, profileRuleLinks.ruleId.equalsExp(rules.id)),
    ]);

    query.where(
      (profileRuleLinks.profileId.isNull() |
              (profileRuleLinks.profileId.equals(profileId) &
                  profileRuleLinks.scene.equalsValue(RuleScene.added))) &
          profileRuleLinks.ruleId.isNotInQuery(disabledIdsQuery),
    );

    query.orderBy([
      OrderingTerm.desc(
        profileRuleLinks.profileId.isNull().caseMatch<int>(
          when: {const Constant(true): const Constant(1)},
          orElse: const Constant(0),
        ),
      ),
      OrderingTerm.desc(profileRuleLinks.order),
    ]);

    return query.map((row) {
      final ruleData = row.readTable(rules);
      final order = row.read(profileRuleLinks.order);
      return ruleData.toRule(order);
    });
  }

  Future<List<Rule>> queryAllRules() async {
    return select(rules).map((r) => r.toRule()).get();
  }

  Future<List<ProfileRuleLink>> queryAllLinks() async {
    return select(profileRuleLinks).map((l) => l.toLink()).get();
  }

  Future<void> resetOrders() async {
    final stmt = profileRuleLinks.select();

    stmt.orderBy([
      (t) => OrderingTerm.asc(t.scene),
      //v0.8.92 ordering desc
      (t) => OrderingTerm.desc(t.order),
      (t) => OrderingTerm.desc(t.id),
    ]);

    final links = await stmt.map((item) => item.toLink()).get();
    final keys = indexing.generateNKeys(links.length);
    await batch((b) {
      b.insertAllOnConflictUpdate(
        profileRuleLinks,
        links.mapIndexed((index, item) => item.toCompanion(keys[index])),
      );
    });
  }

  void restoreWithBatch(
    Batch batch,
    Iterable<Rule> rules,
    Iterable<ProfileRuleLink> links,
  ) {
    batch.insertAllOnConflictUpdate(
      this.rules,
      rules.map((item) => item.toCompanion()),
    );
    final ruleIds = rules.map((item) => item.id);
    batch.deleteWhere(this.rules, (t) => t.id.isNotIn(ruleIds));
    // Preserve original link order from backup
    batch.insertAllOnConflictUpdate(
      profileRuleLinks,
      links.map((item) => item.toCompanion()),
    );
    final linkKeys = links.map((item) => item.key);
    batch.deleteWhere(profileRuleLinks, (t) => t.id.isNotIn(linkKeys));
  }

  Future<void> _checkGlobalSnapshot(List<Rule> snapshot) async {
    final current = await queryGlobalAddedRules().get();
    if (!ruleListEquality.equals(snapshot, current) ||
        current.map((rule) => rule.id).toSet().length != current.length) {
      throw StateError('Global rules changed or ambiguous');
    }
  }

  // Disabled links follow the global rule. In older backups the same ID
  // may also hide an added rule in that profile. Keep that exclusion too.
  Future<void> _unlinkGlobal(List<RawProfileRuleLink> links) async {
    final added = {
      for (final link in links)
        if (link.scene == RuleScene.added) (link.profileId, link.ruleId),
    };
    final remove = [
      for (final link in links)
        if (link.profileId == null ||
            (link.scene == RuleScene.disabled &&
                !added.contains((link.profileId, link.ruleId))))
          link.id,
    ];
    for (final keys in remove.slices(400)) {
      final count = await profileRuleLinks.deleteWhere((l) => l.id.isIn(keys));
      if (count != keys.length) throw StateError('Global rule links changed');
    }
  }

  Future<void> deleteGlobalRules(
    Set<int> ids, {
    required List<Rule> snapshot,
  }) => transaction(() async {
    await _checkGlobalSnapshot(snapshot);
    if (!snapshot.map((r) => r.id).toSet().containsAll(ids)) {
      throw StateError('Unknown global rule');
    }
    for (final chunk in ids.toList().slices(400)) {
      final links = await (select(profileRuleLinks)
            ..where((l) => l.ruleId.isIn(chunk)))
          .get();
      await _unlinkGlobal(links);
      final retained = selectOnly(profileRuleLinks)
        ..addColumns([profileRuleLinks.ruleId]);
      await rules.deleteWhere(
        (r) => r.id.isIn(chunk) & r.id.isNotInQuery(retained),
      );
    }
  });

  Future<void> _insertGlobalRow(Rule rule) async {
    // A partial historical import may contain a link without its rule.
    final links = select(profileRuleLinks)
      ..where((l) => l.ruleId.equals(rule.id))
      ..limit(1);
    if (await links.getSingleOrNull() != null) {
      throw StateError('Rule ID in use');
    }
    await into(rules).insert(rule.toCompanion());
  }

  Future<Rule> putGlobalRule(
    Rule draft, {
    required Rule? previous,
    required List<Rule> snapshot,
  }) => transaction(() async {
    await _checkGlobalSnapshot(snapshot);
    if (previous == null) {
      final created = draft.copyWith(
        id: draft.id == -1 ? snowflake.id : draft.id,
        order: indexing.generateKeyBetween(null, snapshot.firstOrNull?.order),
      );
      // Never upsert: a collision might belong to another subscription.
      await _insertGlobalRow(created);
      await into(profileRuleLinks).insert(
        ProfileRuleLink(ruleId: created.id, order: created.order).toCompanion(),
      );
      return created;
    }
    if (draft.id != previous.id || !snapshot.contains(previous)) {
      throw StateError('Unknown global rule');
    }
    final next = draft.copyWith(order: previous.order);
    if (next == previous) return previous;
    final links = await (select(profileRuleLinks)
          ..where((l) => l.ruleId.equals(next.id)))
        .get();
    final shared = links.any(
      (l) => l.profileId != null && l.scene != RuleScene.disabled,
    );
    if (!shared) {
      final count = await (update(rules)..where((r) => r.id.equals(next.id)))
          .write(next.toCompanion());
      if (count != 1) throw StateError('Global rule changed');
      return next;
    }
    // Retain the original scoped IDs, contents and independent ordering.
    final copy = next.copyWith(id: snowflake.id);
    await _insertGlobalRow(copy);
    await _unlinkGlobal(links);
    await batch((b) {
      for (final link in links) {
        if (link.profileId == null || link.scene == RuleScene.disabled) {
          b.insert(
            profileRuleLinks,
            link.toLink().copyWith(ruleId: copy.id).toCompanion(),
          );
        }
      }
    });
    return copy;
  });

  // A historical restore may link one row to multiple profiles or scenes.
  // Never mutate an unowned row or overwrite an edit that landed meanwhile.
  Future<Rule> saveScopedRule(
    int profileId,
    RuleScene scene,
    Rule next, {
    required Rule? previous,
  }) => transaction(() async {
    if (scene == RuleScene.disabled) throw ArgumentError.value(scene);
    await attachedDatabase.requireProfile(profileId);
    final links = await (select(profileRuleLinks)
          ..where((l) => l.ruleId.equals(next.id)))
        .get();
    final existing = await (select(rules)..where((r) => r.id.equals(next.id)))
        .getSingleOrNull();
    final owned = links.where((l) => l.profileId == profileId && l.scene == scene);
    if (previous == null) {
      if (existing != null || links.isNotEmpty) throw StateError('Rule ID in use');
    } else if (owned.length != 1 ||
        existing?.toRule(owned.single.order) != previous) {
      throw StateError('Rule changed');
    }
    if (links.length <= 1) {
      if (existing == null) {
        await into(rules).insert(next.toCompanion());
      } else {
        await (update(rules)..where((r) => r.id.equals(next.id)))
            .write(next.toCompanion());
      }
    } else {
      next = next.copyWith(id: snowflake.id);
      await into(rules).insert(next.toCompanion());
      await profileRuleLinks.deleteWhere((l) => l.id.equals(owned.single.id));
      if (scene == RuleScene.added) {
        // A restored profile may share one ID between its added rule and
        // a disabled global rule. Editing the former must not enable it.
        for (final link in links.where((l) =>
            l.profileId == profileId && l.scene == RuleScene.disabled)) {
          await into(profileRuleLinks).insert(
            link.toLink().copyWith(ruleId: next.id).toCompanion(),
          );
          if (!links.any((l) => l.profileId == null)) {
            await profileRuleLinks.deleteWhere((l) => l.id.equals(link.id));
          }
        }
      }
    }
    await profileRuleLinks.insertOnConflictUpdate(
      ProfileRuleLink(
        ruleId: next.id,
        profileId: profileId,
        scene: scene,
        order: next.order,
      ).toCompanion(),
    );
    return next;
  });

  Future<int?> _targetGroup(int profileId, Rule? rule) async {
    if (rule?.ruleTarget == null || rule?.ruleAction == RuleAction.SUB_RULE) {
      return null;
    }
    final groups = attachedDatabase.proxyGroups;
    final row = await (groups.select()..where((g) =>
        g.profileId.equals(profileId) & g.name.equals(rule!.ruleTarget!)))
        .getSingleOrNull();
    return row?.id;
  }

  Future<({Rule saved, int? previousGroup})> saveCustomEdit(
    int profileId, Rule next, Rule? previous, {
    List<ProxyGroup>? expectedGroups,
  }) => transaction(() async {
    if (expectedGroups != null) {
      final current = await attachedDatabase.proxyGroupsDao.query(profileId).get();
      if (!const ListEquality<ProxyGroup>().equals(current, expectedGroups)) {
        throw StateError('The group graph changed');
      }
    }
    final previousGroup = await _targetGroup(profileId, previous);
    final saved = await saveScopedRule(
      profileId, RuleScene.custom, next, previous: previous,
    );
    return (saved: saved, previousGroup: previousGroup);
  });

  // Later fills, owner deletion, group edits and rule edits supersede this
  // undo. A database failure, in contrast, must still reach the apply queue.
  Future<void> undoCustomEdit(
    int profileId, Rule? previous, ({Rule saved, int? previousGroup}) edit,
  ) => transaction(() async {
    final saved = edit.saved;
    final rows = await queryProfileCustomRules(profileId).get();
    if (!rows.contains(saved)) return;
    if (previous == null) {
      await deleteScopedRules(profileId, RuleScene.custom, [saved]);
    } else {
      if (await _targetGroup(profileId, previous) != edit.previousGroup) return;
      await saveScopedRule(
        profileId, RuleScene.custom, previous.copyWith(id: saved.id),
        previous: saved,
      );
    }
  });

  Future<void> deleteScopedRules(
    int profileId,
    RuleScene scene,
    List<Rule> expected,
  ) => transaction(() async {
    if (scene == RuleScene.disabled) throw ArgumentError.value(scene);
    if (expected.isEmpty) return;
    final current = await _query(profileId: profileId, scene: scene).get();
    final byId = {for (final rule in current) rule.id: rule};
    if (expected.any((rule) => byId[rule.id] != rule)) {
      throw StateError('Selection changed');
    }
    // Stay below SQLite's bind parameter limit even for large subscriptions.
    for (final batch in expected.slices(400)) {
      final ids = batch.map((rule) => rule.id);
      await profileRuleLinks.deleteWhere((l) =>
          l.profileId.equals(profileId) &
          l.scene.equalsValue(scene) &
          l.ruleId.isIn(ids));
      final retained = selectOnly(profileRuleLinks)..addColumns([profileRuleLinks.ruleId]);
      await rules.deleteWhere((r) => r.id.isIn(ids) & r.id.isNotInQuery(retained));
    }
  });

  Future<void> putProfileAddedRule(int profileId, Rule rule) {
    return _put(rule, profileId: profileId, scene: RuleScene.added);
  }

  Future<void> putProfileCustomRule(int profileId, Rule rule) {
    return _put(rule, profileId: profileId, scene: RuleScene.custom);
  }

  Future<void> putProfileDisabledRule(int profileId, Rule rule) {
    return _put(rule, profileId: profileId, scene: RuleScene.added);
  }

  void setCustomRulesWithBatch(int profileId, Batch b, Iterable<Rule> rules) {
    _setWithBatch(b, rules, profileId: profileId, scene: RuleScene.custom);
  }

  // A displayed global ID can become a profile-only rule after a split.
  // Validate the original row in the same transaction as the toggle.
  Future<void> setGlobalRuleDisabled(
    int profileId,
    Rule expected, {
    required bool disabled,
  }) => transaction(() async {
    await attachedDatabase.requireProfile(profileId);
    final current = await queryGlobalAddedRules().get();
    if (!current.contains(expected)) throw StateError('Global rule changed');
    final links = await (select(profileRuleLinks)..where((l) =>
        l.profileId.equals(profileId) & l.ruleId.equals(expected.id))).get();
    final previous = links.firstWhereOrNull((l) => l.scene == RuleScene.disabled);
    if ((previous != null) == disabled) return;

    // Disabled links are keyed by ID. Detach an imported added rule before
    // toggling the global one, preserving its existing visibility and order.
    final added = links.firstWhereOrNull((l) => l.scene == RuleScene.added);
    if (added != null) {
      final own = expected.copyWith(id: snowflake.id);
      await into(rules).insert(own.toCompanion());
      await profileRuleLinks.deleteWhere((l) => l.id.equals(added.id));
      await into(profileRuleLinks).insert(
        added.toLink().copyWith(ruleId: own.id).toCompanion(),
      );
      if (previous != null) {
        await into(profileRuleLinks).insert(
          previous.toLink().copyWith(ruleId: own.id).toCompanion(),
        );
      }
    }
    if (disabled) {
      await into(profileRuleLinks).insert(ProfileRuleLink(
        ruleId: expected.id,
        profileId: profileId,
        scene: RuleScene.disabled,
      ).toCompanion());
    } else {
      final count = await profileRuleLinks.deleteWhere((l) => l.id.equals(previous!.id));
      if (count != 1) throw StateError('Global rule setting changed');
    }
  });

  Future<void> orderGlobalRule({
    required List<Rule> snapshot,
    required int ruleId,
    required String order,
  }) => transaction(() async {
    await _checkGlobalSnapshot(snapshot);
    final count = await (profileRuleLinks.update()
          ..where((l) => l.profileId.isNull() & l.ruleId.equals(ruleId)))
        .write(ProfileRuleLinksCompanion(order: Value(order)));
    if (count != 1) throw StateError('Global rule changed');
  });

  Future<int> orderProfileAddedRule(
    int profileId, {
    required int ruleId,
    required String order,
  }) async {
    return _order(
      ruleId: ruleId,
      order: order,
      profileId: profileId,
      scene: RuleScene.added,
    );
  }

  Future<int> orderProfileCustomRule(
    int profileId, {
    required int ruleId,
    required String order,
  }) async {
    return _order(
      ruleId: ruleId,
      order: order,
      profileId: profileId,
      scene: RuleScene.custom,
    );
  }

  // Called inside the group save transaction. Imported backups may have
  // multiple links to one rule. Split those rows before changing a target.
  Future<Set<int>> renameCustomRuleTarget(
    int profileId, {
    required String oldName,
    required String newName,
  }) async {
    final matches = await (select(rules).join([
      innerJoin(profileRuleLinks, profileRuleLinks.ruleId.equalsExp(rules.id)),
    ])..where(rules.ruleTarget.equals(oldName) &
        rules.ruleAction.equalsValue(RuleAction.SUB_RULE).not())).get();
    final byRule = groupBy(matches, (row) => row.readTable(rules).id);
    final changed = <int>{};
    await batch((b) {
      for (final entry in byRule.entries) {
        final links = entry.value.map((row) => row.readTable(profileRuleLinks));
        final owned = links.where((link) =>
            link.profileId == profileId && link.scene == RuleScene.custom);
        if (owned.isEmpty) continue;
        final link = owned.single;
        changed.add(entry.key);
        if (links.length == 1) {
          b.update(
            rules,
            RulesCompanion(ruleTarget: Value(newName)),
            where: (row) => row.id.equals(entry.key),
          );
        } else {
          final copy = entry.value.first.readTable(rules).toRule().copyWith(
            id: snowflake.id,
            ruleTarget: newName,
          );
          b.insert(rules, copy.toCompanion());
          b.deleteWhere(profileRuleLinks, (row) => row.id.equals(link.id));
          b.insert(profileRuleLinks, ProfileRuleLink(
            profileId: profileId,
            ruleId: copy.id,
            scene: RuleScene.custom,
            order: link.order,
          ).toCompanion());
        }
      }
    });
    return changed;
  }

  JoinedSelectStatement<HasResultSet, dynamic> _getSelectStatement({
    int? profileId,
    RuleScene? scene,
  }) {
    final query = select(rules).join([
      innerJoin(profileRuleLinks, profileRuleLinks.ruleId.equalsExp(rules.id)),
    ]);

    query.where(
      profileId == null
          ? profileRuleLinks.profileId.isNull()
          : profileRuleLinks.profileId.equals(profileId) &
                profileRuleLinks.scene.equalsValue(scene),
    );

    query.orderBy([OrderingTerm.asc(profileRuleLinks.order)]);

    return query;
  }

  Selectable<Rule> _query({int? profileId, RuleScene? scene}) {
    final query = _getSelectStatement(profileId: profileId, scene: scene);

    return query.map((row) {
      return row.readTable(rules).toRule(row.read(profileRuleLinks.order));
    });
  }

  Future<int> _order({
    required int ruleId,
    required String order,
    int? profileId,
    RuleScene? scene,
  }) async {
    final stmt = profileRuleLinks.update();
    stmt.where((t) {
      return (profileId == null
              ? t.profileId.isNull()
              : t.profileId.equals(profileId)) &
          t.ruleId.equals(ruleId) &
          t.scene.equalsValue(scene);
    });
    return stmt.write(ProfileRuleLinksCompanion(order: Value(order)));
  }

  Future<int> _put(Rule rule, {int? profileId, RuleScene? scene}) async {
    return transaction(() async {
      final row = await rules.insertOnConflictUpdate(rule.toCompanion());
      if (row == 0) {
        return 0;
      }
      return profileRuleLinks.insertOnConflictUpdate(
        ProfileRuleLink(
          ruleId: rule.id,
          profileId: profileId,
          scene: scene,
          order: rule.order,
        ).toCompanion(),
      );
    });
  }

  void _setWithBatch(
    Batch b,
    Iterable<Rule> rules, {
    int? profileId,
    RuleScene? scene,
  }) {
    b.insertAll(
      this.rules,
      rules.map((item) => item.toCompanion()),
    );

    b.deleteWhere(
      profileRuleLinks,
      (t) =>
          (profileId == null
              ? t.profileId.isNull()
              : t.profileId.equals(profileId)) &
          (scene == null ? const Constant(true) : t.scene.equalsValue(scene)),
    );

    final keys = indexing.generateNKeys(rules.length);

    b.insertAll(
      profileRuleLinks,
      rules.mapIndexed(
        (index, item) => ProfileRuleLink(
          ruleId: item.id,
          profileId: profileId,
          scene: scene,
        ).toCompanion(keys[index]),
      ),
    );

    // The caller removed only its former links and unreferenced rows.
    // Do not sweep unrelated historical rows during a profile-local fill.
  }
}

extension RawRuleExt on RawRule {
  Rule toRule([String? order]) {
    return Rule(
      id: id,
      ruleAction: ruleAction,
      content: content,
      ruleTarget: ruleTarget,
      ruleProvider: ruleProvider,
      subRule: subRule,
      noResolve: noResolve,
      src: src,
      order: order,
    );
  }
}

extension RulesCompanionExt on Rule {
  RulesCompanion toCompanion() {
    return RulesCompanion.insert(
      id: Value(id),
      ruleAction: ruleAction,
      content: Value(content),
      ruleTarget: Value(ruleTarget),
      ruleProvider: Value(ruleProvider),
      subRule: Value(subRule),
      noResolve: Value(noResolve),
      src: Value(src),
    );
  }
}
