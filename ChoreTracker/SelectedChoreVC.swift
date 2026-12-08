//
//  ViewController.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 11/20/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import UIKit
import CoreData

class SelectedChoreVC: UIViewController, UITableViewDelegate, UITableViewDataSource, NSFetchedResultsControllerDelegate {

    @IBOutlet weak var tableView: UITableView!
    @IBOutlet weak var segment: UISegmentedControl!

    private let store = ChoreStore.shared
    private var controller: NSFetchedResultsController<ChoreEvent>?

    var itemToEdit: ChoreType?

    override func viewDidLoad() {
        super.viewDidLoad()

        tableView.delegate = self
        tableView.dataSource = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64

        title = itemToEdit?.name

        guard let loadError = store.loadError else {
            attemptFetch()
            return
        }
        presentStoreError(loadError)
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Dispose of any resources that can be recreated.
    }

    private func configureCell(_ cell: SelectedChoreCell, indexPath: IndexPath) {
        guard let controller else { return }
        cell.configureCell(chore: controller.object(at: indexPath))
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard let event = controller?.object(at: indexPath) else { return }
        performSegue(withIdentifier: "ChoreDetailsVC", sender: event)
    }

    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        guard let destination = segue.destination as? ChoreDetailsVC else { return }

        switch segue.identifier {
        case "ChoreDetailsVC":
            destination.itemToEdit = sender as? ChoreEvent
        case "ChoreDetailsVCNew":
            destination.currentChoreType = itemToEdit
        default:
            break
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: "SelectedChoreCell", for: indexPath) as? SelectedChoreCell else {
            return UITableViewCell()
        }
        configureCell(cell, indexPath: indexPath)
        return cell
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        controller?.sections?[section].numberOfObjects ?? 0
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        controller?.sections?.count ?? 0
    }

    func attemptFetch() {
        guard let choreType = itemToEdit else { return }

        let fetchRequest: NSFetchRequest<ChoreEvent> = ChoreEvent.fetchRequest()
        let ascDateSort = NSSortDescriptor(key: "date", ascending: true)
        let descDateSort = NSSortDescriptor(key: "date", ascending: false)

        // Matched on the relationship rather than the type's name, so events of two types that
        // happen to share a name cannot mix, and a type with no name still lists its events.
        fetchRequest.predicate = NSPredicate(format: "choreType = %@ AND date != nil", choreType)

        switch segment.selectedSegmentIndex {
        case 0: fetchRequest.sortDescriptors = [descDateSort]
        case 1: fetchRequest.sortDescriptors = [ascDateSort]
        default: fetchRequest.sortDescriptors = [descDateSort]
        }

        let controller = NSFetchedResultsController(
            fetchRequest: fetchRequest,
            managedObjectContext: store.viewContext,
            sectionNameKeyPath: nil,
            cacheName: nil
        )
        controller.delegate = self
        self.controller = controller

        do {
            try controller.performFetch()
        } catch {
            presentStoreError(error)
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
        case .insert:
            if let newIndexPath {
                tableView.insertRows(at: [newIndexPath], with: .fade)
            }
        case .delete:
            if let indexPath {
                tableView.deleteRows(at: [indexPath], with: .fade)
            }
        case .update:
            if let indexPath,
               let cell = tableView.cellForRow(at: indexPath) as? SelectedChoreCell {
                configureCell(cell, indexPath: indexPath)
            }
        case .move:
            if let indexPath {
                tableView.deleteRows(at: [indexPath], with: .fade)
            }
            if let newIndexPath {
                tableView.insertRows(at: [newIndexPath], with: .fade)
            }
        @unknown default:
            tableView.reloadData()
        }
    }

}
