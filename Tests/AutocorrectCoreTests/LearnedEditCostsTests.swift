import Foundation
import Testing
@testable import AutocorrectCore

struct LearnedEditCostsTests {
    private func data(duplicate: Bool = false, wrongTotal: Bool = false) throws -> Data {
        var events: [[String:Any]] = [
            ["operation":"delete","intended":"l","observed":"","count":100],
            ["operation":"insert","intended":"","observed":"e","count":100],
            ["operation":"substitute","intended":"a","observed":"o","count":100],
            ["operation":"transpose","intended":"or","observed":"ro","count":100]]
        if duplicate { events.append(events[0]) }
        return try JSONSerialization.data(withJSONObject:[
            "schema":1,"research_only":true,"source_revision":"252ee893b75dbf6186facf9ffda5fc4bc5dc9eca",
            "source_license":"CC BY-SA 4.0","results":["train":["operation_delete":wrongTotal ? 99:100,
            "operation_insert":100,"operation_substitute":100,"operation_transpose":100],"train_events":events]])
    }
    @Test func directionAndBoundedAdjustments() throws {
        let model=try LearnedEditCosts(data:data())
        #expect(model.cost(typed:"",candidate:"l")==1.25)
        #expect(model.cost(typed:"e",candidate:"")==1.25)
        #expect(model.cost(typed:"",candidate:"z")==2.75)
        #expect(model.cost(typed:"o",candidate:"a")! < model.cost(typed:"a",candidate:"o")!)
        #expect(abs(model.cost(typed:"ro",candidate:"or")!-0.65)<1e-12)
    }
    @Test func weightedPathsAndLimits() throws {
        let model=try LearnedEditCosts(data:data())
        #expect(model.cost(typed:"hello",candidate:"hello")==0)
        #expect(model.cost(typed:"heo",candidate:"hello")==2.5)
        #expect(model.cost(typed:"A",candidate:"a")==nil)
        #expect(model.cost(typed:String(repeating:"a",count:33),candidate:"a")==nil)
    }
    @Test func validatesAggregate() {
        #expect(throws: LearnedEditCosts.ValidationError.invalidEvent) { try LearnedEditCosts(data:data(duplicate:true)) }
        #expect(throws: LearnedEditCosts.ValidationError.invalidReport) { try LearnedEditCosts(data:data(wrongTotal:true)) }
    }
}
