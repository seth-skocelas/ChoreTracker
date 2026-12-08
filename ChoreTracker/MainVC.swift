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

    private let store = ChoreStore.shared
    private var controller: NSFetchedResultsController<ChoreType>?

    override func viewDidLoad() {
        super.viewDidLoad()

        tableView.delegate = self
        tableView.dataSource = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64

        guard let loadError = store.loadError else {
            seedIfNeededAndFetch()
            return
        }
        presentStoreError(loadError)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        tableView.reloadData()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Dispose of any resources that can be recreated.
    }

    /// Seeds the starting chore list on a brand-new store, then fetches. A failure is shown rather
    /// than swallowed, because a fetch error used to be answered with "no chores exist", which
    /// seeded a second copy of the list over a store that merely could not be read.
    private func seedIfNeededAndFetch() {
        do {
            if try store.hasChoreTypes() == false {
                try store.seedDefaultChoreTypes()
            }
        } catch {
            presentStoreError(error)
            return
        }
        attemptFetch()
    }

    private func configureCell(_ cell: ChoreCell, at indexPath: IndexPath) {
        guard let controller else { return }
        let choreType = controller.object(at: indexPath)
        let recentEvent = try? store.mostRecentEvent(for: choreType)
        cell.configureCell(choreType: choreType, recentEvent: recentEvent)
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard let choreType = controller?.object(at: indexPath) else { return }
        performSegue(withIdentifier: "SelectedChoreVC", sender: choreType)
    }

    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        if segue.identifier == "SelectedChoreVC",
           let destination = segue.destination as? SelectedChoreVC,
           let chore = sender as? ChoreType {
            destination.itemToEdit = chore
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: "ChoreCell", for: indexPath) as? ChoreCell else {
            return UITableViewCell()
        }
        configureCell(cell, at: indexPath)
        return cell
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        controller?.sections?[section].numberOfObjects ?? 0
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        controller?.sections?.count ?? 0
    }

    func attemptFetch() {
        let fetchRequest: NSFetchRequest<ChoreType> = ChoreType.fetchRequest()
        let dateSort = NSSortDescriptor(key: "mostRecent", ascending: false)
        let nameSort = NSSortDescriptor(key: "name", ascending: true)

        switch segment.selectedSegmentIndex {
        case 0: fetchRequest.sortDescriptors = [dateSort, nameSort]
        case 1: fetchRequest.sortDescriptors = [nameSort, dateSort]
        default: fetchRequest.sortDescriptors = [dateSort, nameSort]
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
            if let indexPath = newIndexPath {
                tableView.insertRows(at: [indexPath], with: .fade)
            }
        case .delete:
            if let indexPath = indexPath {
                tableView.deleteRows(at: [indexPath], with: .fade)
            }
        case .update:
            if let indexPath = indexPath,
               let cell = tableView.cellForRow(at: indexPath) as? ChoreCell {
                configureCell(cell, at: indexPath)
            }
        case .move:
            if let indexPath = indexPath {
                tableView.deleteRows(at: [indexPath], with: .fade)
            }
            if let newIndexPath = newIndexPath {
                tableView.insertRows(at: [newIndexPath], with: .fade)
            }
        @unknown default:
            tableView.reloadData()
        }
    }

}
