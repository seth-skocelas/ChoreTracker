//
//  ChoreType+CoreDataProperties.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/31/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import Foundation
import CoreData


extension ChoreType {

    @nonobjc public class func fetchRequest() -> NSFetchRequest<ChoreType> {
        return NSFetchRequest<ChoreType>(entityName: "ChoreType");
    }

    @NSManaged public var name: String?
    @NSManaged public var mostRecent: NSDate?
    /// Days between expected completions. 0 means no schedule is set, so the chore is only a log.
    @NSManaged public var intervalDays: Int32
    /// An explicit next-completion date that overrides `intervalDays`, or nil when unset.
    @NSManaged public var dueDate: Date?
    /// When the type was archived. nil means it is active; archived types leave the home list.
    @NSManaged public var archivedAt: Date?
    /// Position in the user's manual order, assigned by Manage chores. Existing stores get one
    /// assigned on first launch after this upgrade; ties fall back to the name.
    @NSManaged public var sortIndex: Int32
    @NSManaged public var choreEvent: NSSet?

}

// MARK: Generated accessors for choreEvent
extension ChoreType {

    @objc(addChoreEventObject:)
    @NSManaged public func addToChoreEvent(_ value: ChoreEvent)

    @objc(removeChoreEventObject:)
    @NSManaged public func removeFromChoreEvent(_ value: ChoreEvent)

    @objc(addChoreEvent:)
    @NSManaged public func addToChoreEvent(_ values: NSSet)

    @objc(removeChoreEvent:)
    @NSManaged public func removeFromChoreEvent(_ values: NSSet)

}
