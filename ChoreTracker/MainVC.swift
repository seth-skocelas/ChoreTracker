//
//  MainVC.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 11/20/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import UIKit
import CoreData

class MainVC: UIViewController, UITableViewDelegate, UITableViewDataSource, NSFetchedResultsControllerDelegate {
    
    @IBOutlet weak var tableView: UITableView!
    @IBOutlet weak var segment: UISegmentedControl!
    
    var controller: NSFetchedResultsController<ChoreType>!
    
    
    
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        tableView.delegate = self
        tableView.dataSource = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        
        if (!doChoreTypesExist()) {
            createChoreTypes()
        }
        
        attemptFetch()
    }
    
    override func viewDidAppear(_ animated: Bool) {
        
        super.viewDidAppear(animated)
        tableView.reloadData()
        
    }
    
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Dispose of any resources that can be recreated.
    }
    
    func configureCell (cell: ChoreCell, indexPath: IndexPath) {
        
        let choreType = controller.object(at: indexPath)
        
        cell.configureCell(choreType: choreType, recentEvent: getRecentChoreEvent(choreType: choreType))
        
    }
    
    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        
        performSegue(withIdentifier: "SelectedChoreVC", sender: controller.object(at: indexPath))
        
    }
    
    
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        
        if segue.identifier == "SelectedChoreVC" {
            
            if let destination = segue.destination as? SelectedChoreVC {
                
                if let chore = sender as? ChoreType {
                    
                    destination.itemToEdit = chore
                }
                
            }
            
        }
        
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        
        let cell = tableView.dequeueReusableCell(withIdentifier: "ChoreCell", for: indexPath) as! ChoreCell
        configureCell(cell: cell, indexPath: indexPath)
        return cell
        
    }
    
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        
        if let sections = controller.sections {
            
            let sectionInfo = sections[section]
            return sectionInfo.numberOfObjects
            
        }
        
        return 0
        
    }
    
    func numberOfSections(in tableView: UITableView) -> Int {
        
        if let sections = controller.sections {
            
            return sections.count
            
        }
        
        return 0
        
    }
    
    func attemptFetch() {
        
        let fetchRequest: NSFetchRequest<ChoreType> = ChoreType.fetchRequest()
        let dateSort = NSSortDescriptor(key: "mostRecent", ascending: false)
        let nameSort = NSSortDescriptor(key: "name", ascending: true)
        
        
        if segment.selectedSegmentIndex == 0 {
         
            fetchRequest.sortDescriptors = [dateSort, nameSort]
         
        } else if segment.selectedSegmentIndex == 1 {
         
            fetchRequest.sortDescriptors = [nameSort, dateSort]
         
        }
        
        
        let controller = NSFetchedResultsController(fetchRequest: fetchRequest, managedObjectContext: context, sectionNameKeyPath: nil, cacheName: nil)
        controller.delegate = self
        
        self.controller = controller
        
        do {
            
            try controller.performFetch()
            
        } catch {
            
            let error = error as NSError
            print("\(error)")
            
        }
        
    }
    
    
    @IBAction func segmentChanged(_ sender: Any) {
        
        attemptFetch()
        tableView.reloadData()
        
    }
    
    
    func controllerWillChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        
        tableView.beginUpdates()
        
    }
    
    func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        
        tableView.endUpdates()
        
    }
    
    func controller(_ controller: NSFetchedResultsController<NSFetchRequestResult>, didChange anObject: Any, at indexPath: IndexPath?, for type: NSFetchedResultsChangeType, newIndexPath: IndexPath?) {
        
        switch type {
            
        case.insert:
            if let indexPath = newIndexPath {
                
                tableView.insertRows(at: [indexPath], with: .fade)
                
            }
        case.delete:
            if let indexPath = indexPath {
                
                tableView.deleteRows(at: [indexPath], with: .fade)
                
            }
        case.update:
            if let indexPath = indexPath {
                
                if let cell = tableView.cellForRow(at: indexPath) as? ChoreCell {
                    configureCell(cell: cell, indexPath: indexPath)
                }
            }
            break
        case.move:
            if let indexPath = indexPath {
                tableView.deleteRows(at: [indexPath], with: .fade)
            }
            if let indexPath = newIndexPath {
                tableView.insertRows(at: [indexPath], with: .fade)
            }
            break
        @unknown default:
            tableView.reloadData()
        }
        
    }
    
    
    func generateTestData() {
        
        
        let choreType = ChoreType(context: context)
        choreType.name = "Vacuum"
        
        
        let chore = ChoreEvent(context: context)
        chore.choreType = choreType
        chore.date = NSDate(timeIntervalSinceNow: 0)
        chore.notes = "Chore 1"
        
        let choreType2 = ChoreType(context: context)
        choreType2.name = "Mop"
        
        let chore2 = ChoreEvent(context: context)
        chore2.choreType = choreType2
        chore2.date = NSDate(timeIntervalSinceNow: 0)
        chore2.notes = "Chore 2"
        
        
        ad.saveContext()
        
        
    }
    
    /// The most recent logged event for a chore type, or nil when it has never been logged.
    /// Returns nil instead of inserting a throwaway `ChoreEvent`, which used to leave empty
    /// events in the shared context for the next save to persist.
    func getRecentChoreEvent(choreType: ChoreType) -> ChoreEvent? {
        
        let fetchRequest: NSFetchRequest<ChoreEvent> = ChoreEvent.fetchRequest()
        let dateSort = NSSortDescriptor(key: "date", ascending: false)
        fetchRequest.sortDescriptors = [dateSort]
        fetchRequest.predicate = NSPredicate(format: "date != nil and choreType.name == %@", choreType.name ?? "")
        fetchRequest.fetchLimit = 1
        
        do {
            
            return try context.fetch(fetchRequest).first
            
        } catch {
            
            print("Failed to fetch the most recent event for \(choreType.name ?? "?"): \(error)")
            return nil
            
        }
        
    }
    
    
    func createChoreTypes() {
        
        let chore = ChoreType(context: context)
        chore.name = "Vacuum"
        
        let chore2 = ChoreType(context: context)
        chore2.name = "Mop"
        
        let chore3 = ChoreType(context: context)
        chore3.name = "Kitchen"
        
        let chore4 = ChoreType(context: context)
        chore4.name = "Dishwasher"
        
        let chore5 = ChoreType(context: context)
        chore5.name = "Bathroom"
        
        let chore6 = ChoreType(context: context)
        chore6.name = "Laundry"
        
        let chore7 = ChoreType(context: context)
        chore7.name = "Groceries"
        
        let chore8 = ChoreType(context: context)
        chore8.name = "Misc."
        
        let chore9 = ChoreType(context: context)
        chore9.name = "Dusting"
        
        ad.saveContext()
        
        
    }
    
    
    func doChoreTypesExist() -> Bool {
        
        let fetchRequest: NSFetchRequest<ChoreType> = ChoreType.fetchRequest()
        
        do {
            
            let chores = try context.fetch(fetchRequest)
            if chores.count == 0 {
                
                return false
                
            } else {
                
                return true
            }
            
        } catch {
            
            //this needs to be handled properly
            return false
            
        }
        
    }

    
}

