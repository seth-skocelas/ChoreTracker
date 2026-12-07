//
//  ChoreTypeCell.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/21/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import UIKit

class ChoreTypeCell: UITableViewCell {
    
    @IBOutlet weak var choreName: UILabel!
    @IBOutlet weak var completionDate: UILabel!
    @IBOutlet weak var choreNotes: UITextView!
    
    func configureCell(chore: ChoreType) {
        choreName.text = chore.name
        applyNotesBorder()
    }

    /// `CALayer.borderColor` is a static `CGColor` snapshot, so the semantic separator has to be
    /// resolved against this cell's trait collection and refreshed on appearance change.
    private func applyNotesBorder() {
        choreNotes.layer.borderWidth = 1
        choreNotes.layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)

        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            applyNotesBorder()
        }
    }
}
