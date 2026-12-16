package app.archivewatch.android.data

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.sql.Connection
import java.sql.DriverManager

/** Every facet combines with every other, and a list's count is the size of the
 *  grid it opens (Apple `tools/test_facets.swift`, against the live catalog). */
class CatalogFacetsTest {
    private lateinit var db: Connection

    @Before
    fun open() {
        db = DriverManager.getConnection("jdbc:sqlite::memory:")
        db.createStatement().use { s ->
            s.execute("CREATE TABLE items (archiveID TEXT, contentType TEXT, decade INTEGER, runtimeSeconds INTEGER)")
            s.execute("CREATE TABLE item_genres (archiveID TEXT, genre TEXT)")
            s.execute("CREATE TABLE item_keywords (archiveID TEXT, keyword TEXT)")
            s.execute("CREATE TABLE item_studios (archiveID TEXT, studio TEXT)")
            s.execute("""INSERT INTO items VALUES
                ('noir','feature-film',1940,5000), ('noirShort','short-film',1940,900),
                ('drama','feature-film',1950,6000), ('docDrama','feature-film',1940,4000),
                ('cartoonDoc','animation',1940,400), ('show','tv-series',1940,NULL),
                ('ad','commercial',1940,60)""")
            s.execute("""INSERT INTO item_genres VALUES ('noir','Drama'), ('drama','Drama'),
                ('docDrama','Drama'), ('docDrama','Documentary'), ('cartoonDoc','Documentary'), ('show','Drama')""")
            s.execute("INSERT INTO item_keywords VALUES ('noir','film noir'), ('noirShort','film noir')")
            s.execute("INSERT INTO item_studios VALUES ('noir','PRC'), ('noir','PRC'), ('drama','PRC')")
        }
    }

    @After
    fun close() = db.close()

    private fun ids(f: CatalogFacets): Set<String> {
        val (where, binds) = f.where()
        return db.prepareStatement("SELECT i.archiveID FROM items i WHERE $where").use { st ->
            binds.forEachIndexed { i, b -> st.setObject(i + 1, b) }
            st.executeQuery().use { rs -> buildSet { while (rs.next()) add(rs.getString(1)) } }
        }
    }

    @Test
    fun documentaryAndAGenreKeepsBoth() =
        assertEquals(setOf("docDrama"), ids(CatalogFacets(contentType = "documentary", genre = "Drama")))

    @Test
    fun aThemeKeepsEveryOtherFilter() {
        assertEquals(setOf("noir", "noirShort"), ids(CatalogFacets(keyword = "film noir")))
        assertEquals(setOf("noir"), ids(CatalogFacets("feature-film", "Drama", 1940,
            RuntimeBand.HOUR_TO_90, "film noir", "PRC")))
    }

    @Test
    fun televisionAndCommercialsStayOutOfFilms() {
        assertTrue(ids(CatalogFacets()).none { it == "show" || it == "ad" })
        assertEquals(setOf("show"), ids(CatalogFacets(contentType = "tv-series", genre = "Drama", decade = 1940)))
    }

    @Test
    fun aListCountsTheGridItOpens() {
        val given = CatalogFacets(decade = 1940)
        val (where, binds) = given.where()
        db.prepareStatement(CatalogFacets.groupedSQL(CatalogFacet.STUDIO, where, "")).use { st ->
            binds.forEachIndexed { i, b -> st.setObject(i + 1, b) }
            st.executeQuery().use { rs ->
                rs.next()
                // PRC is recorded twice for one film, and its other film is from the 1950s.
                assertEquals(ids(given.with(CatalogFacet.STUDIO, "PRC")).size, rs.getInt(2))
                assertEquals(1, rs.getInt(2))
            }
        }
    }

    @Test
    fun aHiddenCategoryHidesWhatItsGridShows() {
        fun left(hidden: Set<String>) = db.createStatement().use { st ->
            st.executeQuery("SELECT i.archiveID FROM items i WHERE 1 = 1" + CatalogFacets.hiddenSQL(hidden)).use { rs ->
                buildSet { while (rs.next()) add(rs.getString(1)) }
            }
        }
        // By subject, not by type; a cartoon tagged Documentary is not one.
        assertTrue("docDrama" !in left(setOf("documentary")))
        assertTrue(left(setOf("documentary")).containsAll(setOf("cartoonDoc", "drama", "show")))
        assertTrue("show" !in left(setOf("tv-series")))
    }

    @Test
    fun namesReadAsWords() {
        assertEquals("World War II", CatalogFacet.THEME.title("world war ii"))
        assertEquals("Based on novel or book", CatalogFacet.THEME.title("based on novel or book"))
        assertEquals(listOf("Silent", "1920s"),
            CatalogFacets(contentType = "silent-film", decade = 1920).summary)
    }
}
