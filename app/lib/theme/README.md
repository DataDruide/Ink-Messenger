# ShadowSpeak Theme

`mystic_theme.dart` definiert ein dunkles Material-3-Theme. `MysticPalette`
und `buildMysticDarkTheme()` bleiben als Kompatibilitaetsnamen erhalten;
die aktuellen Werte kommen aus `MatrixPalette` und
`buildMatrixDarkTheme()`.

## Typografie

Die Groessen sind plattformabhaengige Theme-Vorgaben, keine vollstaendige
Abbildung aller nativen HIG-/Material-Semantikstile:

| Stil | iOS/macOS | Android/andere |
|---|---:|---:|
| App-Bar-/Title-Large | 17 | 20 |
| Body-Large | 17 | 16 |
| Title-Medium | 17 | 16 |
| Body-Medium | 15 | 14 |
| Body-Small | 13 | 12 |
| Navigation-Label | 11 | 12 |

Das Theme setzt keine eigene Font-Family und deaktiviert die systemseitige
Textskalierung nicht. Layouts muessen weiterhin mit vergroesserten
Barrierefreiheits-Schriftgroessen getestet werden.

## Farben und Navigation

Die Palette verwendet dunkle Gruentoene mit hellem Gruen als Akzent.
NavigationBar-Hoehe: 78 auf iOS/macOS, 72 auf anderen Plattformen;
Icon-Groesse: 23 bzw. 24. Aenderungen an Groessen sollten auf kleinen
Bildschirmen und mit vergroesserter Textskalierung geprueft werden.
