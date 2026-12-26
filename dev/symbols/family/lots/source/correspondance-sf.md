# Correspondance SF Symbols → icônes de la famille

Source : `core-platform-ios/docs/design/icon-inventory-2026-12-13.md` (section 4). Une icône de la famille a toujours deux faces : le contour remplace la face *outline* du symbole, le plein remplace sa face *.fill*. Les variantes barrées, à badge ou à moitié pleines d'un même dessin sont regroupées sur une ligne.

- **Exclus** : `apple.logo` et `g.circle` (les chartes Apple et Google imposent leur marque) ; les glyphes déjà remplacés par les PR #2897 (cœur) et #2898 (Réglages).
- **Reprise** : une icône existante de la famille, de même sens, est réutilisée telle quelle.
- **158 dessins nouveaux**, répartis en 11 lots.
- **4 compléments hors inventaire** (lot 12) : icônes demandées en plus des glyphes SF.
- **Flèches et chevrons** : aisselles vives depuis le 2026-12-24 (liste dans `sources/aisselles.py`).

## Lot 1 — Alertes et statuts (22 nouveaux, installés le 2026-12-14)

| Icône | Glyphes SF | Sites restants | Statut |
|---|---|---|---|
| `alerte` | `exclamationmark.triangle`, `exclamationmark.triangle.fill` | 29 | installée |
| `avertissement` | `exclamationmark.circle`, `exclamationmark.circle.fill` | 5 | installée |
| `erreur-synchro` | `exclamationmark.arrow.circlepath` | 1 | installée |
| `coche` | `checkmark` | 4 | installée |
| `valide` | `checkmark.circle`, `checkmark.circle.fill` | 12 | installée |
| `certifie` | `checkmark.seal`, `checkmark.seal.fill` | 5 | installée |
| `info` | `info.circle`, `info.circle.fill` | 3 | installée |
| `question` | `questionmark.circle` | 1 | installée |
| `fermer` | `xmark` | 27 | installée |
| `croix-cercle` | `xmark.circle`, `xmark.circle.fill` | 5 | installée |
| `ajouter-cercle` | `plus.circle.fill` | 3 | installée |
| `retirer-cercle` | `minus.circle`, `minus.circle.fill` | 5 | installée |
| `rond` | `circle`, `circle.fill` | 7 | installée |
| `rond-pointille` | `circle.dashed`, `circle.dotted`, `circle.dashed.inset.filled` | 5 | installée |
| `interdit` | `nosign`, `circle.slash` | 3 | installée |
| `horloge` | `clock`, `clock.fill` | 9 | installée |
| `sablier` | `hourglass` | 4 | installée |
| `wifi` | `wifi` | 1 | installée |
| `wifi-barre` | `wifi.slash` | 2 | installée |
| `wifi-alerte` | `wifi.exclamationmark` | 2 | installée |
| `options` | `ellipsis` | 6 | installée |
| `masquer` | `eye.slash` | 6 | installée |
| `activite` | `clock.arrow.circlepath` | 1 | reprise de `activite` |

## Lot 2 — Personnes et contacts (18 nouveaux, installés le 2026-12-14)

| Icône | Glyphes SF | Sites restants | Statut |
|---|---|---|---|
| `profil-cercle` | `person.crop.circle`, `person.crop.circle.fill` | 8 | installée |
| `inscription` | `person.badge.plus`, `person.crop.circle.badge.plus` | 9 | reprise de `inscription` (rééquilibrée le 2026-12-20 : profil décalé, pastille) |
| `unfollow` | `person.crop.circle.badge.minus` | 5 | reprise de `unfollow` (rééquilibrée le 2026-12-20 : profil décalé, pastille) |
| `profil-valide` | `person.crop.circle.badge.checkmark` | 6 | installée (rééquilibrée le 2026-12-20 : profil décalé, pastille) |
| `profil-question` | `person.crop.circle.badge.questionmark` | 3 | installée (rééquilibrée le 2026-12-20 : profil décalé, pastille) |
| `profil-retire` | `person.crop.circle.badge.xmark` | 1 | installée (rééquilibrée le 2026-12-20 : profil décalé, pastille) |
| `profil-horloge` | `person.badge.clock` | 1 | installée (rééquilibrée le 2026-12-20 : profil décalé, pastille) |
| `profil-bouclier` | `person.badge.shield.checkmark` | 1 | installée (rééquilibrée le 2026-12-20 : profil décalé, pastille) |
| `compte` | `person.crop.rectangle` | 1 | reprise de `compte` |
| `personnes` | `person.2`, `person.2.fill`, `person.2.circle`, `person.3` | 13 | installée (même dessin repris pour `amis` le 2026-12-20) |
| `main-levee` | `hand.raised`, `hand.raised.fill` | 6 | installée |
| `main-barree` | `hand.raised.slash`, `hand.raised.slash.fill` | 2 | installée |
| `pouce-bas` | `hand.thumbsdown` | 4 | installée |
| `arobase` | `at` | 4 | installée |
| `enveloppe` | `envelope` | 6 | installée |
| `telephone` | `phone` | 4 | installée |
| `commentaire-a-lignes` | `text.bubble` | 2 | reprise de `commentaire-a-lignes` |
| `sous-titres` | `captions.bubble` | 1 | installée |
| `message-valide` | `checkmark.message` | 1 | installée |
| `repondre` | `arrowshape.turn.up.left`, `arrowshape.turn.up.left.fill` | 2 | installée |
| `boite-reception` | `tray` | 2 | installée |
| `signaler` | `flag`, `flag.fill` | 7 | installée |

## Lot 3 — Médias et son (18 nouveaux, installés le 2026-12-14)

| Icône | Glyphes SF | Sites restants | Statut |
|---|---|---|---|
| `note` | `music.note` | 9 | installée |
| `note-barree` | `music.note.slash` | 1 | installée |
| `haut-parleur` | `speaker.wave.2`, `speaker.wave.2.fill` | 2 | installée |
| `haut-parleur-faible` | `speaker.wave.1` | 1 | installée |
| `haut-parleur-muet` | `speaker.slash`, `speaker.slash.fill` | 4 | installée |
| `onde-audio` | `waveform` | 2 | installée |
| `video-lecture` | `play.rectangle`, `play.rectangle.fill`, `rectangle.on.rectangle.angled` | 5 | installée |
| `camera-video` | `video.fill` | 2 | installée |
| `camera-video-barree` | `video.slash.fill` | 1 | installée |
| `pellicule` | `film` | 1 | installée |
| `galerie-c-fisheye` | `photo` | 2 | reprise de `galerie-c-fisheye` |
| `pip` | `pip` | 1 | installée |
| `publications` | `rectangle.stack` | 2 | installée |
| `stockage` | `square.stack.3d.up` | 1 | reprise de `stockage` |
| `copier` | `square.on.square` | 1 | reprise de `copier` |
| `carrousel` | `square.fill.on.square.fill` | 1 | installée |
| `compte` | `rectangle.portrait.on.rectangle.portrait` | 1 | reprise de `compte` |
| `agrandir` | `arrow.up.left.and.arrow.down.right` | 4 | installée |
| `reduire` | `arrow.down.right.and.arrow.up.left` | 2 | installée |
| `page-cornee` | `book.pages`, `book.closed.fill` | 2 | installée |
| `dossier` | `folder` | 1 | installée |
| `clavier` | `keyboard` | 3 | installée |

## Lot 4 — Caméra (12 nouveaux, installés le 2026-12-14)

| Icône | Glyphes SF | Sites restants | Statut |
|---|---|---|---|
| `filtres` | `camera.filters` | 4 | installée (redessinée le 2026-12-24 : cercles tournants) |
| `eclair` | `bolt`, `bolt.fill` | 4 | installée |
| `eclair-barre` | `bolt.slash` | 1 | installée |
| `eclair-auto` | `bolt.badge.automatic` | 1 | installée (lettres arrondies le 2026-12-24) |
| `retourner-camera` | `arrow.triangle.2.circlepath.camera` | 1 | installée (flèches redessinées le 2026-12-24) |
| `format` | `aspectratio` | 1 | installée |
| `grille` | `squareshape.split.3x3` | 1 | installée |
| `grille-desactivee` | `square.dashed` | 1 | installée |
| `grain` | `circle.grid.3x3` | 1 | installée |
| `minuteur-3` | `3.circle` | 1 | installée |
| `minuteur-10` | `10.circle` | 1 | installée |
| `effacer-gauche` | `delete.left`, `delete.left.fill` | 3 | installée |

## Lot 5 — Texte et listes (16 nouveaux, installés le 2026-12-14)

| Icône | Glyphes SF | Sites restants | Statut |
|---|---|---|---|
| `aligner-gauche` | `text.alignleft` | 4 | installée |
| `aligner-centre` | `text.aligncenter` | 1 | installée |
| `aligner-droite` | `text.alignright` | 1 | installée |
| `texte` | `textformat` | 3 | installée (lettres arrondies le 2026-12-24) |
| `abc` | `textformat.abc` | 1 | installée (lettres arrondies le 2026-12-24) |
| `lettre` | `character` | 1 | installée (lettres arrondies le 2026-12-24) |
| `lettre-surlignee` | `character.textbox` | 1 | installée (lettres arrondies le 2026-12-24) |
| `taille-texte` | `textformat.size` | 1 | installée (lettres arrondies le 2026-12-24) |
| `citation` | `text.quote` | 1 | installée |
| `texte-barre` | `text.badge.xmark` | 1 | installée |
| `liste` | `list.bullet`, `list.bullet.rectangle` | 2 | installée |
| `diese` | `number` | 1 | installée |
| `retour-ligne` | `return` | 1 | installée |
| `filtrer` | `line.3.horizontal.decrease` | 3 | installée |
| `curseurs` | `slider.horizontal.3` | 1 | installée |
| `remplir-recherche` | `arrow.up.left` | 1 | installée |

## Lot 6 — Éditeur : outils (16 nouveaux, installés le 2026-12-14)

| Icône | Glyphes SF | Sites restants | Statut |
|---|---|---|---|
| `ciseaux` | `scissors` | 1 | installée |
| `recadrer` | `crop.rotate` | 1 | installée |
| `pivoter` | `rotate.left` | 1 | installée |
| `annuler` | `arrow.uturn.backward`, `arrow.uturn.forward` | 4 | installée |
| `actualiser` | `arrow.clockwise`, `arrow.counterclockwise` | 4 | installée |
| `baguette` | `wand.and.stars` | 1 | installée |
| `etincelles` | `sparkles` | 3 | installée |
| `miroir` | `arrow.trianglehead.left.and.right.righttriangle.left.righttriangle.right` | 1 | installée |
| `calques` | `square.3.layers.3d.top.filled` | 1 | installée |
| `decouper` | `rectangle.split.3x1`, `timeline.selection` | 2 | installée |
| `compresser` | `rectangle.compress.vertical` | 1 | installée |
| `vitesse` | `speedometer` | 1 | installée |
| `continuer` | `arrow.right.square` | 1 | installée |
| `brouillon-programme` | `square.and.arrow.down.badge.clock` | 2 | installée |
| `carre` | `square.fill`, `rectangle.fill` | 2 | installée |
| `selecteur` | `chevron.up.chevron.down` | 1 | installée |
| `partage-avion` | `paperplane`, `paperplane.fill` | 2 | reprise de `partage-avion` |

## Lot 7 — Éditeur : réglages image (6 nouveaux, installés le 2026-12-15)

| Icône | Glyphes SF | Sites restants | Statut |
|---|---|---|---|
| `affichage` | `sun.max.fill` | 1 | reprise de `affichage` |
| `lune` | `moon`, `moon.fill` | 4 | installée |
| `contraste` | `circle.lefthalf.filled`, `circle.tophalf.filled`, `circle.bottomhalf.filled`, `triangle.lefthalf.filled` | 6 | installée |
| `saturation` | `drop.halffull` | 1 | installée |
| `temperature` | `thermometer.medium` | 1 | installée |
| `tourbillon` | `hurricane` | 1 | installée |
| `vagues` | `water.waves` | 1 | installée |

## Lot 8 — Carte et lieux (13 nouveaux, installés le 2026-12-15)

| Icône | Glyphes SF | Sites restants | Statut |
|---|---|---|---|
| `localisation` | `location`, `location.fill` | 5 | installée |
| `localisation-barree` | `location.slash` | 2 | installée |
| `repere` | `mappin` | 1 | installée |
| `repere-barre` | `mappin.slash` | 1 | installée |
| `repere-cercle` | `mappin.circle`, `mappin.circle.fill` | 5 | installée |
| `repere-cercle-barre` | `mappin.slash.circle` | 3 | installée |
| `repere-sol` | `mappin.and.ellipse` | 4 | installée |
| `langue` | `globe.europe.africa`, `globe.europe.africa.fill` | 2 | reprise de `langue` |
| `ville-c-immeuble-l` | `building.2.fill` | 1 | reprise de `ville-c-immeuble-l` |
| `deplacer` | `arrow.up.and.down.and.arrow.left.and.right` | 1 | installée |
| `trophee` | `trophy.fill` | 2 | installée |
| `boutique` | `storefront.fill` | 1 | installée |
| `avion` | `airplane` | 2 | installée |
| `calendrier` | `calendar` | 2 | installée |
| `mallette` | `briefcase` | 1 | installée |

## Lot 9 — Wallet, émotes et fêtes (15 nouveaux, installés le 2026-12-15)

| Icône | Glyphes SF | Sites restants | Statut |
|---|---|---|---|
| `coeur-cercle` | `heart.circle.fill` | 1 | installée |
| `flamme` | `flame`, `flame.fill` | 2 | installée |
| `cadeau` | `gift` | 1 | installée |
| `palette` | `paintpalette` | 1 | installée |
| `appli-badge` | `app.badge`, `app.badge.checkmark` | 2 | installée |
| `lien-externe` | `arrow.up.forward.circle` | 1 | installée |
| `couverts` | `fork.knife` | 1 | installée |
| `feuille` | `leaf` | 1 | installée |
| `ampoule` | `lightbulb` | 1 | installée |
| `cotillon` | `party.popper`, `party.popper.fill` | 2 | installée |
| `coeur` | `heart` | 1 | reprise de `coeur` |
| `tasse` | `cup.and.saucer` | 1 | installée |
| `infini` | `infinity` | 1 | installée |
| `main-salut` | `hand.wave` | 1 | installée |
| `panier-retrait` | `cart.badge.minus` | 1 | installée |
| `copyright` | `c.circle` | 1 | installée |

## Lot 10 — Appareils et connexions (11 nouveaux, installés le 2026-12-15)

| Icône | Glyphes SF | Sites restants | Statut |
|---|---|---|---|
| `telephone-mobile` | `iphone`, `candybarphone` | 3 | installée |
| `tablette` | `ipad` | 1 | installée |
| `ordinateur` | `laptopcomputer`, `pc` | 2 | installée |
| `appareils` | `laptopcomputer.and.iphone` | 2 | installée |
| `telephone-ondes` | `iphone.radiowaves.left.and.right` | 1 | installée |
| `antenne` | `antenna.radiowaves.left.and.right` | 1 | installée |
| `telephone-verrouille` | `lock.iphone` | 1 | installée |
| `cle-scan` | `key.viewfinder` | 1 | installée |
| `serveur` | `server.rack` | 1 | installée |
| `bouclier` | `shield` | 1 | installée |
| `securite-interactions` | `checkmark.shield.fill` | 1 | reprise de `securite-interactions` |
| `applis-liees` | `app.connected.to.app.below.fill` | 1 | installée |
| `envoi` | `arrow.up` | 1 | reprise de `envoi` |

## Lot 11 — Documents et données (11 nouveaux, installés le 2026-12-15)

| Icône | Glyphes SF | Sites restants | Statut |
|---|---|---|---|
| `document` | `doc.text` | 1 | installée |
| `document-recherche` | `doc.text.magnifyingglass` | 1 | installée |
| `archive` | `doc.zipper` | 1 | installée |
| `telecharger-document` | `arrow.down.doc` | 1 | installée |
| `telecharger` | `arrow.down.circle`, `square.and.arrow.down` | 2 | installée |
| `exporter` | `square.and.arrow.up` | 1 | installée |
| `graphique` | `chart.bar`, `chart.bar.doc.horizontal` | 2 | installée |
| `sante-coeur` | `heart.text.square` | 1 | installée |
| `transparence` | `checkerboard.rectangle` | 1 | installée |
| `mouvement` | `figure.walk.motion` | 1 | installée |
| `bug` | `ant` | 1 | installée |

## Lot 12 — Compléments hors inventaire (4 nouveaux, installés du 2026-12-15 au 2026-12-18)

| Icône | Glyphes SF | Sites restants | Statut |
|---|---|---|---|
| `identification` | `tag` (équivalent, pour l'identification dans les publications) | 0 | installée |
| `commentaire-ouvrir` | — (lien vers la page des commentaires ; bulle de `commentaire-a-lignes` + flèche →) | 0 | installée |
| `commentaire-lien` | — (variante de `commentaire-ouvrir` avec une flèche ↗) | 0 | installée |
| `microphone` | `mic` (équivalent, sans socle) | 0 | installée |
