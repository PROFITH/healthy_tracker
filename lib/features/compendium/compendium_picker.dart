// lib/features/compendium/compendium_picker.dart

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/database/compendium_repository.dart';

/// Abre el buscador del compendio y devuelve la actividad elegida.
Future<CompendiumActivity?> pickCompendiumActivity(
  BuildContext context, {
  required String participantId,
  String title = 'Elige la actividad',
  String? initialHeading,
  CompendiumRepository? repository,
}) {
  return Navigator.of(context).push<CompendiumActivity>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => CompendiumPickerScreen(
        participantId: participantId,
        title: title,
        initialHeading: initialHeading,
        repository: repository,
      ),
    ),
  );
}

/// Buscador del Compendio de Actividades Físicas completo: texto libre (sin
/// tildes, en cualquier orden), filtro por apartado y las últimas elegidas.
class CompendiumPickerScreen extends StatefulWidget {
  final String participantId;
  final String title;
  final String? initialHeading;
  final CompendiumRepository? repository;

  const CompendiumPickerScreen({
    super.key,
    required this.participantId,
    required this.title,
    this.initialHeading,
    this.repository,
  });

  @override
  State<CompendiumPickerScreen> createState() => _CompendiumPickerScreenState();
}

class _CompendiumPickerScreenState extends State<CompendiumPickerScreen> {
  late final CompendiumRepository _repository = widget.repository ?? CompendiumRepository();
  final TextEditingController _query = TextEditingController();
  Timer? _debounce;

  List<String> _headings = [];
  List<CompendiumActivity> _recent = [];
  List<CompendiumActivity> _results = [];
  String? _heading;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _heading = widget.initialHeading;
    _init();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final headings = await _repository.headings();
    final recent = await _repository.recent(widget.participantId);
    if (!mounted) return;
    setState(() {
      _headings = headings;
      _recent = recent;
    });
    await _search();
  }

  Future<void> _search() async {
    setState(() => _loading = true);
    final results = await _repository.search(_query.text, heading: _heading);
    if (!mounted) return;
    setState(() {
      _results = results;
      _loading = false;
    });
  }

  void _onQueryChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), _search);
  }

  @override
  Widget build(BuildContext context) {
    final showRecent = _recent.isNotEmpty && _query.text.isEmpty && _heading == null;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              key: const ValueKey('compendium_search'),
              controller: _query,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Busca: correr, bici, cocinar, ordenador...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _query.clear();
                          _search();
                        },
                      ),
                border: const OutlineInputBorder(),
              ),
              onChanged: _onQueryChanged,
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final heading in [null, ..._headings])
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text(heading ?? 'Todas'),
                      selected: _heading == heading,
                      onSelected: (_) {
                        setState(() => _heading = heading);
                        _search();
                      },
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              children: [
                if (showRecent) ...[
                  const _SectionTitle('Elegidas hace poco'),
                  for (final activity in _recent) _ActivityTile(activity: activity, recent: true),
                  const _SectionTitle('Todas las actividades'),
                ],
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_results.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No hay actividades con esas palabras. Prueba con otra más general '
                      '(por ejemplo «caminar» o «limpiar»).',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  for (final activity in _results) _ActivityTile(activity: activity),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(text, style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}

class _ActivityTile extends StatelessWidget {
  final CompendiumActivity activity;
  final bool recent;
  const _ActivityTile({required this.activity, this.recent = false});

  @override
  Widget build(BuildContext context) => ListTile(
        key: ValueKey('compendium_${activity.code}'),
        leading: recent ? const Icon(Icons.history) : null,
        title: Text(activity.description),
        subtitle: Text(activity.heading),
        onTap: () => Navigator.of(context).pop(activity),
      );
}
