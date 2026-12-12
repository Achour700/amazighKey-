# AmazighKey

AmazighKey est un clavier iOS 26+ en Swift 6. Il réunit le français, l’anglais et le kabyle en alphabet latin sur une disposition AZERTY.

## Ouvrir et installer

1. Ouvrir [AmazighKey.xcodeproj](AmazighKey.xcodeproj) avec Xcode 26 ou plus récent.
2. Choisir la même équipe Apple Developer pour les deux cibles. Les identifiants sont `com.amazighkey.app` et `com.amazighkey.app.keyboard`. Activer `group.com.amazighkey.shared` pour les deux App IDs. Si cette équipe utilise d’autres identifiants, synchroniser les réglages Xcode, les deux entitlements et `SharedContainer.identifier`.
3. Exécuter le schéma `AmazighKeyApp` sur un appareil iOS 26+. Dans Réglages, ajouter AmazighKey via Général → Clavier → Claviers. Activer « Autoriser l’accès complet » pour les fonctions partagées.

## IPA

Le workflow [Build iOS IPA](../../actions/workflows/ipa.yml) compile pour un appareil iOS et publie le fichier `AmazighKey-unsigned.ipa` comme artefact GitHub Actions. L’IPA non signé contient l’app et l’extension arm64. Pour installer sur iPhone, exporter un IPA signé avec les profils Apple Developer des deux cibles et le même App Group.

```bash
# Depuis un Mac avec Xcode 26+, générer une archive IPA non signée.
Scripts/build_ipa.sh

# Exporter un IPA signé avec un fichier ExportOptions.plist adapté à la distribution.
AMAZIGHKEY_DEVELOPMENT_TEAM=VOTRE_EQUIPE \
  Scripts/build_ipa.sh build /chemin/vers/ExportOptions.plist
```

Le Mac doit avoir accès au certificat et aux profils appropriés. L’export est également possible depuis Organizer après Product → Archive.

## Comportement

- **Clavier.** Un appui prolongé ouvre les variantes au-dessus de la touche. Glisser sur un caractère puis relâcher pour l’insérer. La touche **Ɛɣ** donne accès aux dix lettres kabyles. VoiceOver expose les variantes comme actions de la touche.
- **Suggestions.** Les trois dictionnaires sont interrogés ensemble. Les corrections à une édition figurent dans les suggestions. L’utilisateur choisit quand remplacer le mot. Une validation par séparateur ou par suggestion enregistre le mot et le bigramme localement si l’accès complet est actif. Les scores et fréquences de départ sont indicatifs.
- **Apple Intelligence.** Le menu **Texte** envoie uniquement la sélection ou la fin de phrase visible au clavier. L’app traite la demande quand elle est active. Si iOS refuse l’ouverture par le clavier, ouvrir AmazighKey depuis l’écran d’accueil et revenir au champ. Le clavier valide le document et son contexte avant le remplacement. Si le champ a changé, le résultat est copié. Si iOS a recréé l’extension, le dernier résultat de la session de l’app peut être copié depuis l’onglet **Texte**. Les notifications Darwin servent de signal et les requêtes persistent dans l’App Group. Le service protège les mots comportant des caractères kabyles distinctifs et un petit lexique explicite. Les autres termes dépendent du modèle. En mode dégradé, la ponctuation finale est ajoutée pour **Ponctuer**. Les autres actions renvoient le texte avec un message d’indisponibilité.
- **Presse-papiers.** Importer le contenu courant dans l’app ou activer la surveillance pendant que l’app est au premier plan. iOS peut demander une autorisation de collage. La grille du clavier conserve jusqu’à 30 entrées. Les images PNG/JPEG conservent leurs données brutes jusqu’à 8 Mio par entrée. Les `UIImage` sans représentation PNG/JPEG sont encodées. La grille ne décode que les miniatures, chacune d’au plus 300 px. Toucher une image la copie dans le presse-papiers local de l’appareil, puis utiliser **Coller** dans l’app de destination.
- **Dictée.** Apple réserve l’accès au microphone hors des extensions de clavier. La capture utilise `AVAudioEngine` et `SFSpeechAudioBufferRecognitionRequest` dans l’app hôte avec reconnaissance sur l’appareil. Après **Envoyer au clavier**, toucher l’entrée **Dictée** dans **Collages**. La dictée exige un modèle audio compatible. Le français et l’anglais sont configurés. La capture s’arrête quand l’app passe en arrière-plan, en cas d’interruption audio ou après 60 secondes. [Guide Apple des claviers tiers](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html)

## Dictionnaires

Les listes d’exemple sont courtes. Pour déployer un lexique complet, importer des données avec une licence compatible. Le script accepte un fichier TSV `word<TAB>frequency` avec en-tête facultatif ou un tableau JSON de chaînes ou d’objets `{"word":"azul","frequency":950}`. Une colonne de fréquence absente vaut `1`. Plusieurs sources par langue sont possibles. Les mots sont dédupliqués par langue et normalisés en NFC. Un export de Wiktionary ou d’un dictionnaire Dallet doit d’abord être mis sous cette forme.

```bash
python3 Scripts/build_lexicon.py \
  --output AmazighKeyExtension/Resources/lexicon.sqlite \
  --source fr=Dictionaries/fr.tsv \
  --source en=Dictionaries/en.tsv \
  --source kab=Dictionaries/kab.tsv
```

La sortie est remplacée atomiquement. Le dictionnaire est ouvert en lecture seule. La base personnelle dans l’App Group utilise WAL et une transaction unique pour mettre à jour le mot et le bigramme.

## Budget de l’extension

La limite de **45 Mo** et la cible de **5 ms** doivent être mesurées sur iPhone avec le lexique final. Les caches de pages SQLite sont limités à 384 Kio par connexion. Les suggestions utilisent des plages ou tables indexées avec résultats bornés. L’extension grossit sa mémoire de façon ponctuelle lors du transfert d’une image. L’app hôte exécute la dictée, la réduction des images et le modèle Foundation Models.

Dans Instruments, cibler le processus `AmazighKeyExtension`. Observer **Physical Footprint** au lancement, en saisie soutenue, lors d’appuis longs, pendant le défilement de 30 images et lors de la copie d’un original de 8 Mio. Consulter les intervalles **Suggestions** sous le sous-système `com.amazighkey` pour mesurer latence froide et latences p50, p95 et p99.

## Arborescence

```text
.github/workflows/ipa.yml
.gitignore
AmazighKey.xcodeproj/
  project.pbxproj
  xcshareddata/xcschemes/AmazighKeyApp.xcscheme
AmazighKeyApp/
  AmazighKeyApp.swift
  AmazighKeyApp.entitlements
  Info.plist
  Assets.xcassets/
    Contents.json
    AppIcon.appiconset/{Contents.json,AppIcon.png}
  PasteboardMonitor.swift
  RewriteService.swift
  SpeechDictation.swift
AmazighKeyExtension/
  AmazighKeyExtension.entitlements
  Info.plist
  AccentPopup.swift
  ClipboardGrid.swift
  KeyboardViewController.swift
  Lexicon.swift
  SQLite.swift
  WordContext.swift
  Resources/lexicon.sqlite
Shared/
  ClipboardStore.swift
  DictationTransfer.swift
  RewriteMailbox.swift
  SharedContainer.swift
Scripts/
  build_ipa.sh
  build_lexicon.py
Dictionaries/
  fr.tsv
  en.tsv
  kab.tsv
README.md
```
