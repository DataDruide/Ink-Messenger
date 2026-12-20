import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum _NoteFilter { all, open, done }

enum _NoteSort { newest, alphabetical, category }

class DecoyModeScreen extends StatefulWidget {
  final VoidCallback onExit;

  const DecoyModeScreen({super.key, required this.onExit});

  @override
  State<DecoyModeScreen> createState() => _DecoyModeScreenState();
}

class _DecoyModeScreenState extends State<DecoyModeScreen> {
  final TextEditingController _noteController = TextEditingController();
  final TextEditingController _detailController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _titleFocus = FocusNode();
  final FocusNode _detailFocus = FocusNode();

  _NoteFilter _filter = _NoteFilter.all;
  _NoteSort _sort = _NoteSort.newest;
  String _selectedCategory = 'Haushalt';
  String _searchQuery = '';
  Timer? _searchDebounce;

  static const List<String> _categories = <String>[
    'Haushalt',
    'Einkauf',
    'Planung',
  ];

  static const Map<String, Color> _categoryColors = <String, Color>{
    'Haushalt': Color(0xFF6B8E23),
    'Einkauf': Color(0xFFB8860B),
    'Planung': Color(0xFF4682B4),
  };

  final List<_DecoyNoteItem> _notes = <_DecoyNoteItem>[
    _DecoyNoteItem(
      id: '1',
      title: 'Einkaufsliste aktualisieren',
      subtitle: 'Kaffee, Vollkornbrot, Äpfel, Hafermilch',
      category: 'Einkauf',
      done: false,
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
      updatedAt: DateTime.now().subtract(const Duration(hours: 2)),
    ),
    _DecoyNoteItem(
      id: '2',
      title: 'Wochenplanung prüfen',
      subtitle: 'Termine und Rückrufe für die Woche ordnen',
      category: 'Planung',
      done: false,
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
      updatedAt: DateTime.now().subtract(const Duration(days: 1)),
    ),
    _DecoyNoteItem(
      id: '3',
      title: 'Zählerstände notieren',
      subtitle: 'Monatsnotiz für den Haushalt',
      category: 'Haushalt',
      done: true,
      createdAt: DateTime.now().subtract(const Duration(days: 3)),
      updatedAt: DateTime.now().subtract(const Duration(days: 2)),
    ),
  ];

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _noteController.dispose();
    _detailController.dispose();
    _searchController.dispose();
    _titleFocus.dispose();
    _detailFocus.dispose();
    super.dispose();
  }

  List<_DecoyNoteItem> get _filteredNotes {
    Iterable<_DecoyNoteItem> result = _notes;

    switch (_filter) {
      case _NoteFilter.open:
        result = result.where((item) => !item.done);
      case _NoteFilter.done:
        result = result.where((item) => item.done);
      case _NoteFilter.all:
        break;
    }

    final query = _searchQuery.trim().toLowerCase();
    if (query.isNotEmpty) {
      result = result.where((item) {
        return item.title.toLowerCase().contains(query) ||
            item.subtitle.toLowerCase().contains(query) ||
            item.category.toLowerCase().contains(query);
      });
    }

    final list = result.toList();
    switch (_sort) {
      case _NoteSort.newest:
        list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      case _NoteSort.alphabetical:
        list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      case _NoteSort.category:
        list.sort((a, b) {
          final cmp = a.category.compareTo(b.category);
          return cmp != 0 ? cmp : b.updatedAt.compareTo(a.updatedAt);
        });
    }
    return list;
  }

  String _relativeTime(DateTime timestamp) {
    final now = DateTime.now();
    final diff = now.difference(timestamp);
    if (diff.inMinutes < 1) return 'gerade eben';
    if (diff.inMinutes < 60) return 'vor ${diff.inMinutes} Min.';
    if (diff.inHours < 24) return 'vor ${diff.inHours} Std.';
    if (diff.inDays == 1) return 'gestern';
    if (diff.inDays < 7) return 'vor ${diff.inDays} Tagen';
    return '${timestamp.day}.${timestamp.month}.${timestamp.year}';
  }

  void _addNote() {
    final text = _noteController.text.trim();
    if (text.isEmpty) {
      _titleFocus.requestFocus();
      return;
    }

    final detail = _detailController.text.trim();
    final now = DateTime.now();
    final item = _DecoyNoteItem(
      id: now.microsecondsSinceEpoch.toString(),
      title: text,
      subtitle: detail.isEmpty ? 'Notiz · $_selectedCategory' : detail,
      category: _selectedCategory,
      done: false,
      createdAt: now,
      updatedAt: now,
    );

    HapticFeedback.lightImpact();
    setState(() {
      _notes.insert(0, item);
      _noteController.clear();
      _detailController.clear();
    });
    _titleFocus.requestFocus();
  }

  void _toggleDone(_DecoyNoteItem item, bool checked) {
    HapticFeedback.selectionClick();
    setState(() {
      item.done = checked;
      item.updatedAt = DateTime.now();
    });
  }

  void _deleteNote(_DecoyNoteItem item) {
    final index = _notes.indexOf(item);
    if (index == -1) return;

    HapticFeedback.mediumImpact();
    setState(() {
      _notes.removeAt(index);
    });

    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Notiz entfernt'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: 'Rückgängig',
          onPressed: () {
            if (!mounted) return;
            setState(() {
              final targetIndex = index.clamp(0, _notes.length);
              _notes.insert(targetIndex, item);
            });
          },
        ),
      ),
    );
  }

  Future<void> _confirmDelete(_DecoyNoteItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Notiz löschen?'),
        content: Text('„${item.title}" wird dauerhaft entfernt.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      _deleteNote(item);
    }
  }

  Future<void> _editNote(_DecoyNoteItem item) async {
    final titleCtrl = TextEditingController(text: item.title);
    final subtitleCtrl = TextEditingController(text: item.subtitle);
    String category = _categories.contains(item.category)
        ? item.category
        : _categories.first;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final bottomInset = MediaQuery.of(context).viewInsets.bottom;
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Notiz bearbeiten',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    autofocus: true,
                    textInputAction: TextInputAction.next,
                    onSubmitted: (_) => subtitleCtrl.selection = TextSelection(
                      baseOffset: 0,
                      extentOffset: subtitleCtrl.text.length,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Titel',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: subtitleCtrl,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => Navigator.of(sheetContext).pop(true),
                    decoration: const InputDecoration(
                      labelText: 'Ergänzung / Details',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: _categories.map((cat) {
                      final isSelected = category == cat;
                      return ChoiceChip(
                        label: Text(cat),
                        selected: isSelected,
                        onSelected: (_) {
                          setModalState(() => category = cat);
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(false),
                        child: const Text('Abbrechen'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () => Navigator.of(sheetContext).pop(true),
                        child: const Text('Speichern'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    final updatedTitle = titleCtrl.text.trim();
    final updatedSubtitle = subtitleCtrl.text.trim();
    titleCtrl.dispose();
    subtitleCtrl.dispose();

    if (saved == true && updatedTitle.isNotEmpty && mounted) {
      setState(() {
        item.title = updatedTitle;
        item.category = category;
        item.subtitle =
            updatedSubtitle.isEmpty ? 'Notiz · $category' : updatedSubtitle;
        item.updatedAt = DateTime.now();
      });
    }
  }

  void _showContextMenu(_DecoyNoteItem item) {
    HapticFeedback.mediumImpact();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Bearbeiten'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _editNote(item);
                },
              ),
              ListTile(
                leading: Icon(
                  item.done ? Icons.undo_rounded : Icons.check_circle_outline,
                ),
                title: Text(
                  item.done ? 'Als offen markieren' : 'Als erledigt markieren',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _toggleDone(item, !item.done);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.delete_outline,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  'Löschen',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _confirmDelete(item);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final openCount = _notes.where((item) => !item.done).length;
    final visibleNotes = _filteredNotes;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: GestureDetector(
          onLongPress: widget.onExit,
          child: Row(
            children: [
              const Flexible(
                child: Text(
                  'Tagesnotizen',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
              ),
              if (openCount > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$openCount',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          PopupMenuButton<_NoteSort>(
            tooltip: 'Sortierung',
            icon: const Icon(Icons.sort_rounded),
            initialValue: _sort,
            onSelected: (value) {
              HapticFeedback.selectionClick();
              setState(() => _sort = value);
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: _NoteSort.newest,
                child: Text('Neueste zuerst'),
              ),
              PopupMenuItem(
                value: _NoteSort.alphabetical,
                child: Text('Alphabetisch'),
              ),
              PopupMenuItem(
                value: _NoteSort.category,
                child: Text('Nach Kategorie'),
              ),
            ],
          ),
          IconButton(
            tooltip: 'Ansicht schließen',
            icon: const Icon(Icons.lock_outline),
            onPressed: widget.onExit,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _noteController,
                          focusNode: _titleFocus,
                          textInputAction: TextInputAction.next,
                          onSubmitted: (_) => _detailFocus.requestFocus(),
                          onTapOutside: (_) => _titleFocus.unfocus(),
                          decoration: const InputDecoration(
                            hintText: 'Neue Notiz hinzufügen…',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: _addNote,
                        child: const Text('Hinzufügen'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _detailController,
                    focusNode: _detailFocus,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _addNote(),
                    onTapOutside: (_) => _detailFocus.unfocus(),
                    decoration: const InputDecoration(
                      hintText: 'Optionale Ergänzung (z. B. Punkte oder Uhrzeit)',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _categories.map((cat) {
                        final selected = _selectedCategory == cat;
                        final color = _categoryColors[cat] ?? Colors.grey;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            avatar: CircleAvatar(
                              backgroundColor: color,
                              radius: 6,
                            ),
                            label: Text(cat),
                            selected: selected,
                            onSelected: (_) {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedCategory = cat);
                            },
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    onChanged: (value) {
                      _searchDebounce?.cancel();
                      _searchDebounce = Timer(
                        const Duration(milliseconds: 250),
                        () {
                          if (mounted) {
                            setState(() => _searchQuery = value);
                          }
                        },
                      );
                    },
                    decoration: InputDecoration(
                      hintText: 'Notizen durchsuchen…',
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  SegmentedButton<_NoteFilter>(
                    segments: const [
                      ButtonSegment<_NoteFilter>(
                        value: _NoteFilter.all,
                        label: Text('Alle'),
                      ),
                      ButtonSegment<_NoteFilter>(
                        value: _NoteFilter.open,
                        label: Text('Offen'),
                      ),
                      ButtonSegment<_NoteFilter>(
                        value: _NoteFilter.done,
                        label: Text('Erledigt'),
                      ),
                    ],
                    selected: <_NoteFilter>{_filter},
                    onSelectionChanged: (selection) {
                      HapticFeedback.selectionClick();
                      setState(() => _filter = selection.first);
                    },
                  ),
                  const Spacer(),
                  Text(
                    '$openCount offen',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Expanded(
              child: visibleNotes.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _searchQuery.isNotEmpty
                                  ? Icons.search_off_rounded
                                  : Icons.note_add_outlined,
                              size: 48,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _searchQuery.isNotEmpty
                                  ? 'Keine Treffer für „$_searchQuery".'
                                  : _filter == _NoteFilter.done
                                      ? 'Noch keine erledigten Notizen.'
                                      : 'Keine Einträge in dieser Ansicht.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            if (_filter == _NoteFilter.all &&
                                _searchQuery.isEmpty) ...[
                              const SizedBox(height: 12),
                              FilledButton.tonalIcon(
                                onPressed: () => _titleFocus.requestFocus(),
                                icon: const Icon(Icons.add),
                                label: const Text('Erste Notiz erstellen'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      itemCount: visibleNotes.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = visibleNotes[index];
                        final categoryColor =
                            _categoryColors[item.category] ?? Colors.grey;
                        return Semantics(
                          label: '${item.title}, ${item.category}, '
                              '${item.done ? "erledigt" : "offen"}',
                          child: Dismissible(
                            key: ValueKey(item.id),
                            direction: DismissDirection.endToStart,
                            onDismissed: (_) => _deleteNote(item),
                            background: Container(
                              alignment: Alignment.centerRight,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 18),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.errorContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                Icons.delete_outline,
                                color: theme.colorScheme.onErrorContainer,
                              ),
                            ),
                            child: Card(
                              margin: EdgeInsets.zero,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _editNote(item),
                                onLongPress: () => _showContextMenu(item),
                                child: ListTile(
                                  leading: Checkbox(
                                    value: item.done,
                                    onChanged: (checked) => _toggleDone(
                                      item,
                                      checked ?? false,
                                    ),
                                  ),
                                  title: AnimatedDefaultTextStyle(
                                    duration:
                                        const Duration(milliseconds: 180),
                                    style: theme.textTheme.bodyLarge!.copyWith(
                                      decoration: item.done
                                          ? TextDecoration.lineThrough
                                          : null,
                                      color: item.done
                                          ? theme.colorScheme.onSurfaceVariant
                                          : null,
                                    ),
                                    child: Text(item.title),
                                  ),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${item.category} · ${item.subtitle}',
                                      ),
                                      const SizedBox(height: 2),
                                      Row(
                                        children: [
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color: categoryColor,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            _relativeTime(item.updatedAt),
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                              color: theme.colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  isThreeLine: true,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DecoyNoteItem {
  final String id;
  String title;
  String subtitle;
  String category;
  bool done;
  DateTime createdAt;
  DateTime updatedAt;

  _DecoyNoteItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.category,
    required this.done,
    required this.createdAt,
    required this.updatedAt,
  });
}