import 'package:drift/drift.dart' as d;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:jellyone/db/db.dart';
import 'package:jellyone/widgets/media_card.dart';
import 'package:jellyone/widgets/series_card.dart';
import 'package:jellyone/utils/continue_watching.dart';
import 'package:jellyone/utils/custom_scroll.dart';
import 'package:jellyone/utils/watch_progress.dart';
import 'package:jellyone/widgets/continue_watching_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Future<List?> getMovies() async {
    final database = AppDatabase();
    final allMovies = await (database.select(database.moviesTable)
          ..where((tbl) => tbl.watchStatus.equals(0))
          ..orderBy([(t) => d.OrderingTerm.desc(t.releaseDate)])
          ..limit(9))
        .get();
    // print(allMovies);
    await database.close();
    return allMovies;
  }

  Future<List?> getShows() async {
    final database = AppDatabase();
    final allShows = await (database.select(database.series)
          ..where((tbl) => tbl.watchStatus.equals(0))
          ..orderBy([(t) => d.OrderingTerm.desc(t.lastAirDate)])
          ..limit(9))
        .get();
    // print(allShows);
    await database.close();
    return allShows;
  }

  late Future<List<ContinueWatchingItem>> _watching = _loadWatching();

  Future<List<ContinueWatchingItem>> _loadWatching() async {
    final database = AppDatabase();
    try {
      return await loadContinueWatching(database);
    } finally {
      await database.close();
    }
  }

  @override
  void initState() {
    super.initState();
    watchProgressChanged.addListener(_refreshWatching);
  }

  @override
  void dispose() {
    watchProgressChanged.removeListener(_refreshWatching);
    super.dispose();
  }

  /// Reloads the row once progress is saved (the player saves as it closes),
  /// so the title just watched moves to the front, or leaves once finished.
  void _refreshWatching() {
    if (!mounted) return;
    setState(() => _watching = _loadWatching());
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 25),
      child: SingleChildScrollView(
          child: Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            FutureBuilder(
              future: _watching,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.done) {
                  if (snapshot.data != null && snapshot.data!.isNotEmpty) {
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Continue watching',
                            style: TextStyle(fontSize: 22),
                          ),
                          const SizedBox(width: double.infinity, height: 10),
                          SizedBox(
                            height: 242,
                            width: double.infinity,
                            child: ScrollConfiguration(
                              behavior: CustomScrollBehavior(),
                              child: ListView.builder(
                                itemCount: snapshot.data?.length ?? 0,
                                scrollDirection: Axis.horizontal,
                                itemBuilder: (context, index) {
                                  return ContinueWatchingCard(
                                    item: snapshot.data![index],
                                  );
                                },
                              ),
                            ),
                          )
                        ]);
                  }
                }
                return const SizedBox(height: 1);
              },
            ),
            const SizedBox(
              width: double.infinity,
              height: 13,
            ),
            const Text(
              'Latest Movies',
              style: TextStyle(fontSize: 22),
            ),
            const SizedBox(width: double.infinity, height: 10),
            SizedBox(
                height: 340,
                width: double.infinity,
                child: FutureBuilder(
                    future: getMovies(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.done) {
                        if (snapshot.data != null) {
                          return ScrollConfiguration(
                            behavior: CustomScrollBehavior(),
                            child: ListView.builder(
                              itemCount: snapshot.data?.length ?? 0,
                              scrollDirection: Axis.horizontal,
                              itemBuilder: (context, index) {
                                return MediaCard(movie: snapshot.data![index]);
                              },
                            ),
                          );
                        }
                      }
                      return const SizedBox(
                        height: 340,
                        child: Center(
                          child: Text('No movie found'),
                        ),
                      );
                    })),
            const SizedBox(
              width: double.infinity,
              height: 13,
            ),
            const Text(
              'Latest Shows',
              style: TextStyle(fontSize: 22),
            ),
            const SizedBox(width: double.infinity, height: 10),
            SizedBox(
                height: 340,
                width: double.infinity,
                child: FutureBuilder(
                    future: getShows(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.done) {
                        if (snapshot.data != null) {
                          return ScrollConfiguration(
                            behavior: CustomScrollBehavior(),
                            child: ListView.builder(
                              itemCount: snapshot.data?.length ?? 0,
                              scrollDirection: Axis.horizontal,
                              itemBuilder: (context, index) {
                                return SeriesCard(
                                    series: snapshot.data![index]);
                              },
                            ),
                          );
                        }
                      }
                      return const SizedBox(
                        height: 340,
                        child: Center(
                          child: Text('No shows found'),
                        ),
                      );
                    })),
            const SizedBox(width: double.infinity, height: 70),
          ],
        ),
      )),
    );
  }
}
