part of 'input.dart';

class ListInputPage extends ConsumerStatefulWidget {
  final String? Function(String?)? validator;
  final String Function(String)? normalizeSubmittedValue;
  final String title;
  final List<String> items;
  final Widget Function(String item) titleBuilder;
  final Widget Function(String item)? subtitleBuilder;
  final Widget Function(String item)? leadingBuilder;
  final String? valueLabel;
  final String? valueHint;
  final String? addTitle;
  final bool showFieldLabels;

  const ListInputPage({
    super.key,

    this.validator,
    this.normalizeSubmittedValue,
    required this.title,
    required this.items,
    required this.titleBuilder,
    this.leadingBuilder,
    this.valueLabel,
    this.valueHint,
    this.addTitle,
    this.showFieldLabels = true,
    this.subtitleBuilder,
  });

  @override
  ConsumerState createState() => _ListInputPageState();
}

// Both editors own a separate selection provider. Map identity is its key,
// while list identity is the submitted, normalized string.
abstract class _EntryEditorState<W extends ConsumerStatefulWidget, T>
    extends ConsumerState<W> {
  final _key = utils.id;
  late List<T> _items;
  late final List<T> _originItems;

  String get _title;
  IconData get _emptyIcon;
  List<T> _initialItems();
  String _id(T value);
  bool get _changed;
  void _finish();
  Future<void> _handleAddOrEdit();
  Widget _buildItem({
    required T value,
    required int index,
    required int length,
    required bool isSelected,
    required bool isEditing,
  });

  @override
  void initState() {
    super.initState();
    _items = _initialItems();
    _originItems = List<T>.from(_items);
  }

  void _handleReorder(int oldIndex, int newIndex) {
    final nextItems = List<T>.from(_items);
    final item = nextItems.removeAt(oldIndex);
    nextItems.insert(newIndex, item);
    _items = nextItems;
    setState(() {});
  }

  void _handleSelected(T value) {
    ref.read(itemsProvider(_key).notifier).update((state) {
      final newState = Set<String>.from(state)..addOrRemove(_id(value));
      return newState;
    });
  }

  void _handleSelectAll() {
    final ids = _items.map(_id).toSet();
    ref.read(itemsProvider(_key).notifier).update((selected) {
      return selected.containsAll(ids) ? {} : ids;
    });
  }

  void _handleDelete() {
    final selectedItems = ref.read(itemsProvider(_key));
    final newItems = _items
        .where((item) => !selectedItems.contains(_id(item)))
        .toList();
    _items = newItems;
    ref.read(itemsProvider(_key).notifier).value = {};
    setState(() {});
  }

  Future<void> _handleReset() async {
    final res = await globalState.showMessage(
      danger: true,
      confirmText: context.appLocalizations.reset,
      message: TextSpan(text: context.appLocalizations.resetPageChangesTip),
    );
    if (!mounted || res != true) {
      return;
    }
    _items = _originItems;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final selectedItems = ref.watch(itemsProvider(_key));
    return CommonPopScope(
      onPop: (_) {
        if (selectedItems.isNotEmpty) {
          ref.read(itemsProvider(_key).notifier).value = {};
          return false;
        }
        _finish();
        return false;
      },
      child: CommonScaffold(
        backgroundColor: SurgeTheme.of(context).background,
        title: _title,
        appBarActions: [
          if (selectedItems.isNotEmpty)
            SlAppBarIconAction(
              icon: SurgeIcons.delete,
              tooltip: appLocalizations.delete,
              onPressed: _handleDelete,
              tone: SlAppBarActionTone.destructive,
            )
          else if (_changed)
            SlAppBarIconAction(
              icon: SurgeIcons.replay,
              tooltip: appLocalizations.reset,
              onPressed: _handleReset,
            ),
          SlAppBarIconAction(
            icon: selectedItems.isNotEmpty
                ? SurgeIcons.selectAll
                : SurgeIcons.add,
            tooltip: selectedItems.isNotEmpty
                ? appLocalizations.selectAll
                : appLocalizations.add,
            onPressed: () {
              if (selectedItems.isNotEmpty) {
                _handleSelectAll();
              } else {
                _handleAddOrEdit();
              }
            },
          ),
        ],
        body: _items.isEmpty
            ? NullStatus(label: appLocalizations.noData, emptyIcon: _emptyIcon)
            : ReorderableListView.builder(
                padding: const EdgeInsets.only(
                  bottom: 16 + 64,
                  top: 16,
                  left: 16,
                  right: 16,
                ),
                buildDefaultDragHandles: false,
                itemCount: _items.length,
                itemBuilder: (context, index) {
                  final value = _items[index];
                  return _buildItem(
                    value: value,
                    index: index,
                    length: _items.length,
                    isSelected: selectedItems.contains(_id(value)),
                    isEditing: selectedItems.isNotEmpty,
                  );
                },
                proxyDecorator: (child, index, animation) {
                  final value = _items[index];
                  return commonProxyDecorator(
                    _buildItem(
                      value: value,
                      index: index,
                      length: _items.length,
                      isSelected: selectedItems.contains(_id(value)),
                      isEditing: selectedItems.isNotEmpty,
                    ),
                    index,
                    animation,
                  );
                },
                onReorderItem: _handleReorder,
              ),
      ),
    );
  }
}

class _ListInputPageState extends _EntryEditorState<ListInputPage, String> {
  @override
  String get _title => widget.title;
  @override
  IconData get _emptyIcon => SurgeIcons.list;
  @override
  List<String> _initialItems() => widget.items;
  @override
  String _id(String value) => value;
  @override
  bool get _changed => !stringListEquality.equals(_items, _originItems);
  @override
  void _finish() => Navigator.of(context).pop(_items);

  @override
  Future<void> _handleAddOrEdit([String? item]) async {
    final appLocalizations = context.appLocalizations;
    final normalize = widget.normalizeSubmittedValue;
    String? accepted;
    String? uniqueValidator(String? input) {
      accepted = null;
      final value = input == null ? null : normalize?.call(input) ?? input;
      final error = widget.validator?.call(value);
      if (error != null) return error;
      final index = _items.indexWhere((entry) {
        return entry == value;
      });
      final current = item == value;
      if (index != -1 && !current) {
        return appLocalizations.existsTip(appLocalizations.value);
      }
      accepted = value;
      return null;
    }

    final submitted = await globalState.showCommonDialog<String>(
      child: AddDialog(
        autovalidateMode: normalize == null
            ? AutovalidateMode.onUserInteraction
            : AutovalidateMode.disabled,
        valueHint: widget.valueHint,
        showFieldLabels: widget.showFieldLabels,
        valueField: Field(
          label: widget.valueLabel ?? appLocalizations.value,
          value: item ?? '',
          validator: uniqueValidator,
        ),
        title: item != null
            ? appLocalizations.edit
            : widget.addTitle ?? appLocalizations.add,
      ),
    );

    if (!mounted || submitted == null) return;
    final value = normalize == null ? submitted : accepted;
    if (value == null) return;
    final index = _items.indexWhere((entry) {
      return entry == item;
    });
    final nextItems = List<String>.from(_items);
    if (item != null) {
      nextItems[index] = value;
    } else {
      nextItems.add(value);
    }
    _items = nextItems;
    setState(() {});
  }

  @override
  Widget _buildItem({
    required String value,
    required int index,
    required int length,
    required bool isSelected,
    required bool isEditing,
  }) {
    return _EditableEntry(
      key: ValueKey(value),
      selectionLabel: value,
      index: index,
      length: length,
      title: widget.titleBuilder(value),
      subtitle: widget.subtitleBuilder?.call(value),
      leading: widget.leadingBuilder?.call(value),
      selected: isSelected,
      onSelect: () => _handleSelected(value),
      onTap: () => isEditing ? _handleSelected(value) : _handleAddOrEdit(value),
    );
  }
}

class MapInputPage extends ConsumerStatefulWidget {
  final String title;
  final Map<String, String> map;
  final Widget Function(MapEntry<String, String> item) titleBuilder;
  final Widget Function(MapEntry<String, String> item)? subtitleBuilder;
  final Widget Function(MapEntry<String, String> item)? leadingBuilder;
  final String? keyLabel;
  final String? valueLabel;
  final String? keyHint;
  final String? valueHint;
  final String? addTitle;
  final bool showFieldLabels;

  const MapInputPage({
    super.key,

    required this.title,
    required this.map,
    required this.titleBuilder,
    this.leadingBuilder,
    this.keyLabel,
    this.valueLabel,
    this.keyHint,
    this.valueHint,
    this.addTitle,
    this.showFieldLabels = true,
    this.subtitleBuilder,
  });

  @override
  ConsumerState<MapInputPage> createState() => _MapInputPageState();
}

class _MapInputPageState
    extends _EntryEditorState<MapInputPage, MapEntry<String, String>> {
  @override
  String get _title => widget.title;
  @override
  IconData get _emptyIcon => SurgeIcons.code;
  @override
  List<MapEntry<String, String>> _initialItems() => widget.map.entries.toList();
  @override
  String _id(MapEntry<String, String> value) => value.key;
  @override
  bool get _changed =>
      !stringAndStringMapEntryListEquality.equals(_items, _originItems);
  @override
  void _finish() =>
      Navigator.of(context).pop(Map<String, String>.fromEntries(_items));

  @override
  Future<void> _handleAddOrEdit([MapEntry<String, String>? item]) async {
    final appLocalizations = context.appLocalizations;
    String? uniqueValidator(String? value) {
      final index = _items.indexWhere((entry) {
        return entry.key == value;
      });
      final current = item?.key == value;
      if (index != -1 && !current) {
        return appLocalizations.existsTip(appLocalizations.key);
      }
      return null;
    }

    final keyField = Field(
      label: widget.keyLabel ?? appLocalizations.key,
      value: item == null ? '' : item.key,
      validator: uniqueValidator,
    );

    final valueField = Field(
      label: widget.valueLabel ?? appLocalizations.value,
      value: item == null ? '' : item.value,
    );

    final value = await globalState.showCommonDialog<MapEntry<String, String>>(
      child: AddDialog(
        keyField: keyField,
        valueField: valueField,
        keyHint: widget.keyHint,
        valueHint: widget.valueHint,
        showFieldLabels: widget.showFieldLabels,
        title: item != null
            ? appLocalizations.edit
            : widget.addTitle ?? appLocalizations.add,
      ),
    );
    if (!mounted || value == null) return;
    final index = _items.indexWhere((entry) {
      return entry.key == item?.key;
    });

    final nextItems = List<MapEntry<String, String>>.from(_items);
    if (item != null) {
      nextItems[index] = value;
    } else {
      nextItems.add(value);
    }
    _items = nextItems;
    setState(() {});
  }

  @override
  Widget _buildItem({
    required MapEntry<String, String> value,
    required int index,
    required int length,
    required bool isSelected,
    required bool isEditing,
  }) {
    return _EditableEntry(
      key: ValueKey(value),
      selectionLabel: value.key,
      index: index,
      length: length,
      title: widget.titleBuilder(value),
      subtitle: widget.subtitleBuilder?.call(value) ?? Text(value.value),
      leading: widget.leadingBuilder?.call(value),
      selected: isSelected,
      onSelect: () => _handleSelected(value),
      onTap: () => isEditing ? _handleSelected(value) : _handleAddOrEdit(value),
    );
  }
}
