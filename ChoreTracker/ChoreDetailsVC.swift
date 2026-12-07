//
//  ChoreDetailsVCViewController.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/4/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import UIKit
import CoreData


class ChoreDetailsVC: UIViewController, UIPickerViewDataSource, UIPickerViewDelegate, UITextViewDelegate {

    @IBOutlet weak var chorePicker: UIPickerView!
    @IBOutlet weak var datePicker: UIDatePicker!
    @IBOutlet weak var notes: UITextView!
    @IBOutlet var mainView: UIView!
    
    
    var chores = [ChoreType]()
    var itemToEdit: ChoreEvent?
    var currentChoreType: ChoreType?
    weak var activeTextView: UITextView?
    var keyboardSize: CGSize?
    var keyboardSizeRetrieved: Bool = false
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        mainView.bindToKeyboard()
        
        chorePicker.delegate = self
        chorePicker.dataSource = self
        
        notes.delegate = self
        
        applyNotesStyling()
        
        if currentChoreType != nil {
            chores.append(currentChoreType!)
        } else if itemToEdit != nil {
            if let type = itemToEdit?.choreType {
                chores.append(type)
            }
            loadItemData()
        } else {
            getChores()
        }
        
    }
    
    
    /// The notes box uses semantic colours. `CALayer.borderColor` is a static `CGColor` snapshot,
    /// so the separator is resolved against the current trait collection and refreshed when the
    /// appearance changes.
    private func applyNotesStyling() {
        notes.backgroundColor = .secondarySystemBackground
        notes.layer.borderWidth = 1
        notes.layer.borderColor = UIColor.separator.resolvedColor(with: notes.traitCollection).cgColor
        notes.layer.cornerRadius = 8
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)

        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            applyNotesStyling()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        
        super.viewDidAppear(animated)
        notes.isScrollEnabled = false

    }
    
    

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Dispose of any resources that can be recreated.
    }
    
    func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
        
        let chore = chores[row]
        return chore.name
        
    }
    
    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        
        return chores.count
        
    }
    
    func numberOfComponents(in pickerView: UIPickerView) -> Int {
        
        return 1
        
    }
    
    func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        
        
        
    }
    
    
    func getChores() {
        
        let fetchRequest: NSFetchRequest<ChoreType> = ChoreType.fetchRequest()
        let nameSort = NSSortDescriptor(key: "name", ascending: true)
        fetchRequest.sortDescriptors = [nameSort]
        
        do {
            
            self.chores = try context.fetch(fetchRequest)
            
            self.chorePicker.reloadAllComponents()
            
        } catch {
            
            //handle this
            
        }
        
    }
    
    
    /// The most recent logged event for a chore type, or nil when none is left. Returns nil
    /// rather than inserting a throwaway `ChoreEvent` into the shared context.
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

    
    
    func updateMostRecentChoreTypeDate (chore: ChoreEvent, onDelete: Bool, isLastChoreType: Bool) {
        
        //This could be broken out into 2 functions to handle deletion updates separately
        
        guard let name = chore.choreType?.name else { return }
        
        let fetchRequest: NSFetchRequest<ChoreType> = ChoreType.fetchRequest()
        let nameSort = NSSortDescriptor(key: "name", ascending: true)
        fetchRequest.sortDescriptors = [nameSort]
        fetchRequest.predicate = NSPredicate(format: "name = %@", name)
        
        var choreTypes = [ChoreType]()
        
        do {
            
            choreTypes = try context.fetch(fetchRequest)
            
        } catch {
            
            //handle this
            
        }
        
        guard let currentChoreType = choreTypes.first else { return }
        
        if isLastChoreType {
            
            currentChoreType.mostRecent = nil
            
        } else if let date = chore.date as Date?, onDelete || currentChoreType.mostRecent == nil || date > (currentChoreType.mostRecent as Date?) ?? date {
            
            // After a delete the caller passes the new most recent event, so its date replaces
            // the stored one outright rather than only winning a comparison against a stale value.
            currentChoreType.mostRecent = chore.date
            
        }
        
        ad.saveContext()

        
        
    }
    
    
    
    

    @IBAction func savePressed(_ sender: UIButton) {
        
        var chore: ChoreEvent!
        
        if itemToEdit == nil {
            chore = ChoreEvent(context: context)
        } else {
            chore = itemToEdit
        }
        
        chore.choreType = chores[chorePicker.selectedRow(inComponent: 0)]
        chore.date = datePicker.date as NSDate?
        
        if let userNotes = notes.text {
            
            chore.notes = userNotes
            
        }
        
        ad.saveContext()
        
        updateMostRecentChoreTypeDate(chore: chore, onDelete: false, isLastChoreType: false)
        
        _ = navigationController?.popViewController(animated: true)
        
        
    }
    
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool
    {
        if(text == "\n")
        {
            view.endEditing(true)
            return false
        }
        else
        {
            return true
        }
    }
    
    
    func loadItemData() {
        
        if let chore = itemToEdit {
            
            datePicker.date = chore.date! as Date
            notes.text = chore.notes
    
            if let type = chore.choreType {
                
                var index = 0
                repeat {
                    
                    let c = chores[index]
                    if c.name == type.name {
                        
                        chorePicker.selectRow(index, inComponent: 0, animated: false)
                        break
                        
                    }
                    index += 1
                } while (index < chores.count)
                
            }
            
        }
        
    }
    
    @IBAction func deleteChore(_ sender: UIBarButtonItem) {
        
        if let itemToDelete = itemToEdit {
            
            let currentChoreType = itemToDelete.choreType
            
            context.delete(itemToDelete)
            ad.saveContext()
            
            if let choreType = currentChoreType {
                
                if let mostRecent = getRecentChoreEvent(choreType: choreType) {
                    updateMostRecentChoreTypeDate(chore: mostRecent, onDelete: true, isLastChoreType: false)
                } else {
                    // No logged events are left for this chore type.
                    choreType.mostRecent = nil
                    ad.saveContext()
                }
            }
    
        }
        
        _ = navigationController?.popViewController(animated: true)
        
    }
    
    func textViewDidBeginEditing(_ textView: UITextView) {
        
        if (keyboardSizeRetrieved == true) {
            
            self.activeTextView = textView
            //preventKeyboardFromBlockingText()
            
        }
        
    }
    
    func textViewDidEndEditing(_ textView: UITextView) {
        
        if (keyboardSizeRetrieved == true) {
        
            self.activeTextView = nil
            
        } else {
            
            keyboardSizeRetrieved = true
            
        }
        
    }
    
    private func textViewShouldReturn(textView: UITextView) -> Bool {
        textView.resignFirstResponder()
        return true
    }
    
    
    override func viewWillLayoutSubviews(){
        
        super.viewWillLayoutSubviews()

        
    }
    


    
    

}
