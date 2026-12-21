# Note explicative

Cette note raconte comment le problème a été abordé : ce que demande le brief, ce que les données
cachent, les choix faits et ce qu'il reste à faire. Elle sert aussi de support pour le débrief.

## 1. Ce que demande le brief

Le CS veut, chaque lundi, une couleur par client : vert si au moins 80 % des utilisateurs du pool
ont ouvert l'accueil de l'app dans la semaine, orange à partir de 50 %, rouge en dessous. Le but réel
n'est pas la couleur : c'est de **repérer ceux qui décrochent** pour les appeler à temps.

Contraintes : extraction en Python vers BigQuery, transformations en dbt, pipeline rejouable de zéro,
un seul dataset, 4 heures.

## 2. Ce que les données cachent

Avant d'écrire une ligne de modèle, tout a été téléchargé et profilé. Le brief prévient (« les données
ressemblent donc aux nôtres 😉 ») et il y a en effet un piège à peu près partout.

### L'API events (168 322 events distincts, du 29 juin au 22 septembre 2026)

| Constat | Mesure | Traitement |
|---|---|---|
| Les pages se chevauchent | 168 907 lignes reçues, 585 en double | Dédoublonnage sur `id` dans `stg_events` |
| Rate limit et pannes | 429 avec `Retry-After: 2`, et des 503 « upstream timeout » | Réessais automatiques du client HTTP de dlt |
| Un champ change de nom | `occuredAt` jusqu'au 23/08, `occurredAt` ensuite (67 114 events) | Les deux colonnes sont chargées, `coalesce` dans `stg_events` |
| Trois formats de date | `…Z` (85 %), `…+02:00` (10 %), sans fuseau (5 %) | Tout est converti en UTC |
| Le même event sous trois noms | `view-home` 37 159, `view_home` 7 825, `View-Home` 155 | Minuscules et `_` → `-` |
| Des events arrivent en retard | 4,5 % ont plus d'un jour entre l'action et `updatedAt`, jusqu'à 27 jours | Chargement incrémental sur `updatedAt`, scores recalculés à chaque run |
| Des users inconnus | 19 events de 7 users absents de `users.csv` | Ignorés, test en avertissement |

Deux points méritent une explication.

**Les dates sans fuseau sont en UTC.** Ce n'est pas une supposition : pour les events bien formés,
`updatedAt` suit l'action de 2 secondes en médiane. En lisant les dates sans fuseau comme de l'UTC on
retrouve exactement cet écart (2,7 s) ; en les lisant comme de l'heure de Paris on trouverait 2 heures.

**Sans normaliser les noms, 18 % des ouvertures d'accueil disparaissent** et les taux d'activité baissent
d'autant. C'est le piège qui fausse le plus le résultat sans faire planter quoi que ce soit.

### Les trois CSV

| Constat | Mesure | Traitement |
|---|---|---|
| Users en double | 2 024 lignes pour 1 984 ids, 40 ids présents deux fois | On garde la ligne au `updatedAt` le plus récent |
| Adhésions en double | 20 couples (user, pool) répétés à l'identique | `select distinct` |
| `null` écrit en toutes lettres | `null`, `NULL` ou vide selon les lignes, dans `deletedAt` et `leftAt` | Macro `clean_null` |
| Pool fantôme | 3 adhésions vers un pool absent de `pools.csv` | Ignorées, test en avertissement |
| Nom de pool non unique | Deux pools `gotham-tp`, dont un archivé en mai 2026 | La clé est toujours `pool_id` |
| Comptes internes | 5 comptes `@kraaft.co`, dans `kraaft-demo` et aussi admins d'un pool client | Exclus du score |
| Pools archivés | 2 pools, dont `zion-plomberie` archivé le 7 août | Plus scorés à partir de la semaine de l'archivage |
| Comptes supprimés | 55 comptes avec une date de suppression | Sortent du dénominateur à partir de cette date |

## 3. Les choix, et pourquoi

### Ingestion

- **dlt plutôt qu'un script maison.** Pagination, réessais, état incrémental et évolution de schéma sont
  fournis. Le code utile tient en une page, et c'est l'outil de l'équipe.
- **Tout en texte, sans rien corriger.** Si une règle de nettoyage est fausse, on la corrige dans dbt et on
  relance, sans redemander l'historique à l'API. Les types sont déclarés explicitement, sinon dlt devine
  « date » sur une colonne qui contient des `null` littéraux et crée des colonnes parasites.
- **Events en append, pas en merge.** Sur BigQuery, le merge de dlt passe par un second dataset de staging,
  interdit ici. La table brute devient un journal, et `stg_events` garde la dernière version de chaque `id`.
  C'est aussi plus simple à expliquer.
- **CSV en remplacement complet**, puisque ce sont des exports complets faits à la main.
- **Incrémental sur `updatedAt`** via le paramètre `updated_since` de l'API : un event modifié ou arrivé
  en retard est récupéré au run suivant. Vérifié : un second run recharge 0 event.
- **Rejouer de zéro** : `make reset` supprime tables brutes et état, puis recharge tout.

### Modélisation

```
raw_events ──────────► stg_events ──────────► int_user_active_weeks ──┐
                             └──────────────► int_weeks ──┐           ├─► pool_health_weekly
raw_pool_memberships ► stg_pool_memberships ──┐           │           │
raw_users ───────────► stg_users ─────────────┼─► int_pool_members_weekly
raw_pools ───────────► stg_pools ─────────────┘
```

Le score est une division. Le modèle sépare donc les deux moitiés, parce que c'est sur elles que portera
la discussion :

- **le dénominateur** (`int_pool_members_weekly`) : qui compte comme utilisateur du pool cette semaine ;
- **le numérateur** (`int_user_active_weeks`) : qui a ouvert l'accueil cette semaine.

La règle de couleur est dans une seule macro (`health_status`), les seuils dans `dbt_project.yml`.

### Règle métier : ce que le CS n'a pas dit

La règle tient en trois lignes, mais il a fallu trancher six questions. Chacune est à valider avec le CS.

1. **La semaine.** Lundi → dimanche, heure de Paris. Indice que c'est le bon fuseau : le premier event de
   l'API tombe à 00:02 heure de Paris un lundi. En UTC, les ouvertures du lundi avant 2 h du matin
   basculeraient sur la semaine d'avant.
2. **La semaine en cours n'est pas scorée.** Les données s'arrêtent un mardi : un score sur deux jours
   mettrait tout le monde au rouge. « En cours » est déduit de la fraîcheur des données et non de l'horloge.
   Ainsi, si l'ingestion tombe en panne, la table n'invente pas des semaines vides toutes rouges.
3. **Le dénominateur est une photo au dimanche soir** : adhésion ouverte, compte non supprimé, pool non
   archivé. Simple à expliquer (« vos utilisateurs en fin de semaine »). Conséquence assumée : quelqu'un
   arrivé le vendredi compte déjà.
4. **Tous les rôles comptent.** Les invités (`guest`) ouvrent l'app au moins autant que les membres (72 % contre 61 %
   sur la dernière semaine) : les retirer n'aurait pas de justification dans les données.
5. **Les seuils sont inclus** : 80 % pile est vert. « +80 % » peut se lire dans les deux sens ; un test
   unitaire fixe le comportement pour qu'on puisse le changer en connaissance de cause.
6. **Un user dans plusieurs pools** (115 personnes) compte comme actif dans chacun, car un event ne dit pas
   dans quel pool il a eu lieu. C'est la limite la plus gênante : un sous-traitant actif chez un client fait
   paraître actif un autre client où il ne fait rien. La corriger demande le `poolId` dans les events.

### Au-delà de la règle : la tendance

Une couleur seule ne dit pas qui décroche : `atlantide-construction` est rouge depuis juin, ce n'est pas
une nouvelle. La table ajoute donc le taux et la couleur de la semaine précédente, la variation, et une
tendance (`en baisse`, `en hausse`, `stable`, `nouveau`). C'est volontairement minimal.

### Tests

32 tests de données et 1 test unitaire. Bloquants : unicité des clés, une ligne par pool et par semaine,
taux entre 0 et 1, actifs ≤ total. En avertissement seulement : les orphelins et l'apparition d'un nouveau
nom d'event, parce qu'ils ne doivent pas priver le CS de sa table le lundi matin.

## 4. Ce que dit la table

Dernière semaine complète : 14 au 20 septembre 2026, 37 clients.

| | Vert | Orange | Rouge |
|---|---|---|---|
| Début juillet (29/06) | 10 | 20 | 6 |
| Creux d'août (10/08) | 0 | 1 | 34 |
| Dernière semaine (14/09) | 11 | 17 | 9 |

- **Août n'est pas un décrochage** : tout le monde plonge puis remonte le 24 août. Appeler 34 clients
  le 17 août aurait été du bruit. C'est la principale faiblesse de la règle telle qu'énoncée.
- **mordor-terrassement** (183 utilisateurs) : 83 % → 35 %, en baisse régulière dès juillet, jamais remonté.
- **thule-serrurerie** : créé le 1er septembre, 0 ouverture sur 6 utilisateurs en trois semaines.
- **krypton-isolation** : 61 % → 36 % en une semaine.
- **atlantide-construction** (409 utilisateurs) : stable autour de 40 %. Seuls 35 comptes n'ont jamais
  ouvert l'app en 12 semaines : ce sont donc des utilisateurs occasionnels, pas des comptes morts.
- **olympe-charpente** : d'environ 40 % à 89 % depuis fin août.

Ces chiffres ont été recalculés à la main sur les tables brutes pour cinq pools, avec le même résultat.

## 5. Limites à connaître

- **Le dernier score est provisoire.** Environ 3 % des ouvertures d'une semaine arrivent après le lundi
  suivant. Une partie des 11 clients « en baisse » de la dernière semaine peut venir de là.
- **Petits pools.** À 6 utilisateurs, une personne vaut 17 points. Un seuil d'effectif minimal ou une
  moyenne sur plusieurs semaines serait plus juste.
- **`view-home` seul.** Un chef d'équipe qui répond aux notifications sans passer par l'accueil est
  compté inactif. À comparer avec « au moins un event, quel qu'il soit ».
- **Les CSV sont une photo.** L'historique des adhésions vient de `joinedAt` / `leftAt`, mais un changement
  de rôle ou une correction passée ne se voit pas.

## 6. Ce qu'il reste à faire

1. **Exécuter dans `kraaft-hiring-sandbox`.** Le compte Google n'a pas encore accès au projet
   (« Access Denied » le 21/12/2026) : accès à demander à Nate. En attendant, deux vérifications ont été faites :
   - les modèles dbt ont tourné sur BigQuery dans un projet personnel, à partir des mêmes tables brutes :
     tous les tests passent et la table finale est identique à la version DuckDB (432 lignes, 0 écart) ;
   - l'ingestion dlt vers BigQuery, elle, n'a pas pu être testée : ce projet personnel n'a pas de facturation
     et refuse les écritures dont dlt a besoin. C'est donc le seul point où une erreur peut apparaître.

   Une fois l'accès ouvert :
   ```bash
   # dans .env : KRAAFT_DESTINATION=bigquery et KRAAFT_DATASET=<ton-nom>
   make reset
   ```
2. **Inviter sur le repo GitHub privé** (déjà créé) cedricboidin, blancham, natebenkm et musiquarc.
   `brief.rtf` et `.env` sont dans `.gitignore` car ils contiennent le jeton de l'API.
3. **Compléter le README** : temps passé et usage de l'IA.
4. **Relire le message CS** une fois la table BigQuery en place, pour vérifier que les chiffres sont identiques.

## 7. Questions à poser au débrief

- « +80 % » : strictement plus, ou 80 % et plus ?
- Les invités (sous-traitants) doivent-ils peser autant que les salariés du client ?
- Peut-on avoir le `poolId` dans les events ?
- Le CS veut-il être alerté en août, ou faut-il comparer chaque client à sa propre habitude ?
- À quelle heure le lundi la table doit-elle être prête, et qui est prévenu si le run échoue ?
