import 'package:flutter/material.dart';

class DecoyModeScreen extends StatelessWidget {
  final VoidCallback onExit;

  const DecoyModeScreen({super.key, required this.onExit});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tagesnotizen'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Heutige Notizen',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          const ListTile(
            leading: Icon(Icons.check_circle_outline),
            title: Text('Einkaufsliste aktualisieren'),
            subtitle: Text('Kaffee, Brot, Obst'),
          ),
          const ListTile(
            leading: Icon(Icons.schedule),
            title: Text('Wochenplanung prüfen'),
            subtitle: Text('Keine offenen Termine für heute Abend'),
          ),
          const SizedBox(height: 24),
          TextButton(
            onPressed: onExit,
            child: const Text('Zurück'),
          ),
        ],
      ),
    );
  }
}
