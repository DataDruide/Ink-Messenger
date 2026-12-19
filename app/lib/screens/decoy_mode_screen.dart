import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum _NoteFilter { all, open, done }

class DecoyModeScreen extends StatefulWidget {
  final VoidCallback onExit;

  const DecoyModeScreen({super.key, required this.onExit});

  @override
  State<DecoyModeScreen> createState() => _DecoyModeScreenState();
}

class _DecoyModeScreenState extends State<DecoyModeScreen> {
  final TextEditingController _noteController = TextEditingController();
  final TextEditingController _detailController = TextEditingController();

  _NoteFilter _filter = _NoteFilter.all;
  String _selectedCategory = 'Haushalt';

  static const List<String> _categories = <String>[
    'Haushalt',
    'Einkauf',
    'Planung',
  ];

  final List<_DecoyNoteItem> _notes = <_DecoyNoteItem>[
    _DecoyNoteItem(
      id: '1',
      title: 'Einkaufsliste aktualisieren',
      subtitle: 'Kaffee, Vollkornbrot, Äpfel, Hafermilch',
      category: 'Einkauf',
      done: false,
    ),
    _DecoyNoteItem(
      id: '2',
      title: 'Wochenplanung prüfen',
      subtitle: 'Termine und Rückrufe für die Woche ordnen',
      category: 'Planung',
      done: false,
    ),
    _DecoyNoteItem(
      id: '3',
      title: 'Zählerstände notieren',
      subtitle: 'Monatsnotiz für den Haushalt',
      category: 'Haushalt',
      done: true,
    ),
  ];

  @override
  void dispose() {
    _noteController.dispose();
    _detailController.dispose();
    super.dispose();
  }

  List<_DecoyNoteItem> get _filteredNotes {
    switch (_filter) {
      case _NoteFilter.open:
        return _notes.where((item) => !item.done).toList();
      case _NoteFilter.done:
        return _notes.where((item) => item.done).toList();
      case _NoteFilter.all:
        return _notes;
    }
  }

  void _addNote() {
    final text = _noteController.text.trim();
    if (text.isEmpty) return;

    final detail = _detailController.text.trim();
    final item = _DecoyNoteItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: text,
      subtitle: detail.isEmpty ? 'Notiz · $_selectedCategory' : detail,
      category: _selectedCategory,
      done: false,
    );

    HapticFeedback.lightImpact();
    setState(() {
      _notes.insert(0, item);
      _noteController.clear();
      _detailController.clear();
    });
  }

  void _toggleDone(_DecoyNoteItem item, bool checked) {
    HapticFeedback.selectionClick();
    setState(() {
      item.done = checked;
    });
  }

  void _deleteNote(_DecoyNoteItem item) {
    final index = _notes.indexOf(item);
    if (index == -1) return;

    HapticFeedback.lightImpact();
    setState(() {
      _notes.removeAt(index);
    });

    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Notiz entfernt'),
        behavior: SnackBarBehavior.floating,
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
      });
    }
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
          child: const Text(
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
        actions: [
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
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _addNote(),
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
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _addNote(),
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
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(cat),
                            selected: selected,
                            onSelected: (_) {
                              setState(() => _selectedCategory = cat);
                            },
                          ),
                        );
                      }).toList(),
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
                        child: Text(
                          _filter == _NoteFilter.done
                              ? 'Noch keine erledigten Notizen.'
                              : 'Keine Einträge in dieser Ansicht.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      itemCount: visibleNotes.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = visibleNotes[index];
                        return Dismissible(
                          key: ValueKey(item.id),
                          direction: DismissDirection.endToStart,
                          onDismissed: (_) => _deleteNote(item),
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.symmetric(horizontal: 18),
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
                            child: ListTile(
                              leading: Checkbox(
                                value: item.done,
                                onChanged: (checked) =>
                                    _toggleDone(item, checked ?? false),
                              ),
                              title: Text(
                                item.title,
                                style: TextStyle(
                                  decoration: item.done
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              subtitle: Text(
                                '${item.category} · ${item.subtitle}',
                              ),
                              onTap: () => _editNote(item),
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

  _DecoyNoteItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.category,
    required this.done,
  });
}