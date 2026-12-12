# AmazighKey

Un clavier iOS 26+ inspiré du fonctionnement de SwiftKey sur Android : un seul **AZERTY**, avec français, anglais et kabyle en alphabet latin disponibles en même temps. Les suggestions restent locales. Les mots ne sont remplacés que lorsque l’utilisateur choisit une suggestion.

## Activer le clavier

Une fois l’app installée, ouvrir **Réglages → Général → Clavier → Claviers → Ajouter un clavier → AmazighKey**. Dans Notes, Messages ou une autre app, maintenir la touche globe et choisir **AmazighKey**. L’app principale ne sert qu’à expliquer l’activation et à fournir un champ d’essai. iOS garde son propre clavier dans les champs protégés et les apps peuvent refuser les claviers tiers.

- Rangée de chiffres sur l’AZERTY; panneaux ponctuation, symboles et émojis courants via les touches du bas.
- Maintenir une lettre et glisser sur sa variante pour l’insérer. Par exemple E → é ou ɛ, G → ɣ ou ǧ. Les variantes sont aussi disponibles comme actions VoiceOver.
- Majuscules en début de phrase selon les réglages du champ, double appui sur la touche Maj pour les verrouiller et appui long sur Effacer pour répéter la suppression.
- Les trois lexiques internes sont consultés ensemble. Les complétions françaises et anglaises peuvent aussi s’appuyer sur les dictionnaires iOS disponibles. En kabyle, le lexique inclut 15 000 formes du corpus et une liste d’amorçage.
- L’accès complet n’est pas requis pour taper et obtenir des suggestions. Si l’utilisateur le choisit, la base de mots appris est locale, dans l’App Group. Il n’y a aucun appel réseau dans le clavier.

Voir [les sources du lexique et leurs licences](Dictionaries/SOURCES.md).

## Construire et signer

Le workflow **Build iOS IPA** valide le lexique et génère un IPA non signé. Pour une compilation locale, utiliser Xcode 26+ :

```bash
Scripts/build_ipa.sh
```

Le script regénère le lexique avant de lancer Xcode. Pour exécuter directement le projet sans passer par le script, construire d’abord la même ressource :

```bash
python3 Scripts/build_lexicon.py \
  --output AmazighKeyExtension/Resources/lexicon.sqlite \
  --source fr=Dictionaries/fr.tsv --source en=Dictionaries/en.tsv \
  --source kab=Dictionaries/kab.tsv --source kab=Dictionaries/kab-corpus.tsv
```

Pour installer sur iPhone, signer l’app (`com.amazighkey.app`) et l’extension (`com.amazighkey.app.keyboard`) avec la même équipe Apple et les profils de provisionnement appropriés. Les deux cibles utilisent `group.com.amazighkey.shared` pour l’apprentissage optionnel. Si l’équipe nécessite d’autres identifiants, synchroniser les réglages Xcode, les entitlements et `SharedContainer.identifier`.

```bash
AMAZIGHKEY_DEVELOPMENT_TEAM=VOTRE_EQUIPE \
  Scripts/build_ipa.sh build /chemin/vers/ExportOptions.plist
```

## Vérifier sur iPhone

Dans Notes, sélectionner **AmazighKey** avec le globe. Sans changer de langue, essayer `bon`, `hel` et `azu` : chercher respectivement **bonjour**, **hello**, **azul**. Vérifier `ɛ` et `ɣ` par appui-glissé, puis la ponctuation, la suppression répétée et le verrouillage des majuscules. Vérifier portrait/paysage et modes clair/sombre. Les objectifs de **45 Mo** et **5 ms** ne sont pas des mesures : vérifier Physical Footprint et les intervalles Suggestions dans Instruments sur l’iPhone avec le lexique final, y compris les complétions iOS.
