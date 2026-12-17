import unittest
from evaluate import reconstruct, rank, empirical_penalties, metrics, LETTERS

def prompt(text="Cat dog."):
    return {"participant_id":"user13","task_id":"task1","trial_id":"0","prompt_type":"phrase","prompt":text}

def tap(i,letter,x,deleted="False"):
    return {"participant_id":"user13","task_id":"task1","trial_id":"0","ref_char_index_in_prompt":str(i),
            "ref_char":letter,"first_frame_touch_x":str(x),"first_frame_touch_y":"0",
            "timestamp_ms":str(i+1),"was_deleted":deleted}

class HumanWordTests(unittest.TestCase):
    def test_reconstruct_and_exclude_deleted(self):
        centers={k:(i,0) for i,k in enumerate(LETTERS)}
        taps=[tap(i,k,LETTERS.index(k)) for i,k in [(0,"c"),(1,"a"),(2,"t"),(4,"d"),(5,"o"),(6,"g")]]
        taps.append(tap(0,"c",1,"True"))
        rows,audit=reconstruct([prompt()],taps,centers,1,1)
        self.assertEqual(rows,[("user13","cat","cat"),("user13","dog","dog")])
        self.assertEqual(audit["reconstructed_words"],2)
        rows,audit=reconstruct([prompt()],taps+[tap(0,"c",1)],centers,1,1)
        self.assertEqual(len(rows),1)
        self.assertEqual(audit["missing_or_duplicate_alignment"],1)
    def test_known_and_domain_protection(self):
        self.assertEqual(rank("cat",{"cat","car"},{"car":100000},set())[0],None)
        self.assertEqual(rank("cot",{"cat"},{"cat":100000},{"cot"})[0],None)
    def test_empirical_direction_and_ranking(self):
        matrix={i:{o:0 for o in LETTERS} for i in LETTERS}
        for i in LETTERS: matrix[i][i]=100
        matrix["a"]["o"]=20
        penalties=empirical_penalties(matrix)
        self.assertLess(penalties["a"]["o"],penalties["o"]["a"])
        words={"cat","cut"}
        counts={"cat":1000000,"cut":1000000}
        self.assertEqual(rank("cot",words,counts,set(),penalties)[0],"cat")
    def test_report_preserves_denominators(self):
        rows=[("user13","cat","cat"),("user13","cot","cat"),("user14","cat","cut")]
        report=metrics(rows,{"cat","cut"},{"cat":1000000},set(),None)
        self.assertEqual(report["errors"],2)
        self.assertEqual(report["known_error_originals"],1)
        self.assertEqual(report["clean"],1)

if __name__=="__main__":
    unittest.main()
