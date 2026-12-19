import io
import unittest
from zipfile import ZipFile, ZipInfo
from full_corpora import kind, split_for, rows, archive_members, single_member, validate_member, table_member, GIB

class FullCorpusTests(unittest.TestCase):
    def test_error_categories(self):
        for a,b,k in [("dont","don't","apostrophe"),("alot","a lot","spacing"),("cat","cot","substitution"),("teh","the","transposition"),("helo","hello","missing"),("helllo","hello","extra"),("same","same","identity"),("abc","xyz","complex")]:
            self.assertEqual(kind(a,b),k)
    def test_documented_and_generated_headers(self):
        archive=io.BytesIO()
        with ZipFile(archive,"w") as z:
            z.writestr("documented.csv","TEST_SECTION_ID,TYPED WORD,ORIGINAL WORD\n1,dont,don't\n")
            z.writestr("generated.csv","TEST_SECTION_ID,TYPED_WORD,ORIGINAL_WORD\n1,dont,don't\n")
            z.writestr("ambiguous.csv","TYPED WORD,TYPED_WORD\na,b\n")
        with ZipFile(archive) as z:
            for name in ("documented.csv","generated.csv"):
                values=list(rows(z,z.getinfo(name),["TEST_SECTION_ID","TYPED_WORD","ORIGINAL_WORD"]))
                self.assertEqual(values,[{"TEST_SECTION_ID":"1","TYPED_WORD":"dont","ORIGINAL_WORD":"don't"}])
            with self.assertRaises(ValueError):
                list(rows(z,z.getinfo("ambiguous.csv"),["TYPED_WORD"]))

    def test_unopened_large_member_does_not_block_selected_tables(self):
        archive=io.BytesIO()
        with ZipFile(archive,"w") as z:
            z.writestr("raw_log.csv","unused")
            z.writestr("selected.csv","id\n1\n")
        with ZipFile(archive) as z:
            z.getinfo("raw_log.csv").file_size=33*GIB
            files=archive_members(z)
            selected=single_member(files,"selected.csv")
            validate_member(selected,limit=1024)
            self.assertEqual(list(rows(z,selected,["id"])),[{"id":"1"}])
            with self.assertRaises(ValueError):
                validate_member(single_member(files,"raw_log.csv"),limit=GIB)

    def test_labelled_table_aliases_and_ambiguity(self):
        archive=io.BytesIO()
        with ZipFile(archive,"w") as z:
            z.writestr("processed2020/english/test-sections-labelled.csv","unused")
            z.writestr("ITE_words/ac_words_en_temp.csv","unused")
            z.writestr("ITE_words/pred-words-english.csv","unused")
            z.writestr("raw_data/test_sections_en.csv","unused")
            z.writestr("processed2020/finnish/test_sections_labeled_fi.csv","unused")
        with ZipFile(archive) as z:
            files=archive_members(z)
            self.assertEqual(table_member(files,"sections").filename,"processed2020/english/test-sections-labelled.csv")
            self.assertEqual(table_member(files,"ac").filename,"ITE_words/ac_words_en_temp.csv")
            self.assertEqual(table_member(files,"pred").filename,"ITE_words/pred-words-english.csv")
            with self.assertRaises(ValueError):
                table_member(files+[ZipInfo("ITE_words/ac-words-english.csv")],"ac")

    def test_participant_grouping(self):
        self.assertEqual(split_for("same"),split_for("same"))
        self.assertEqual({split_for(str(i)) for i in range(100)},{"train","holdout"})

if __name__=="__main__": unittest.main()
