// MARK: - NewSpotCopy

struct NewSpotCopy {

    // MARK: Properties

    let title: String
    /// The ✓'s; a new spot has a button that says where it goes instead (`NewSpotModel.submitTitle`).
    let submitLabel: String?
    let discardMessage: String
    let discardConfirm: String
    /// Nil in review: the queue's notice says why.
    let saveFailedTitle: String?

    // MARK: Lifecycle

    init(mode: NewSpotForm.Mode, goesToCurators: Bool) {
        switch mode {
        case .new:
            title = ContributeKitStrings.NewSpot.title
            submitLabel = nil
            discardMessage = ContributeKitStrings.NewSpot.Discard.message
            discardConfirm = ContributeKitStrings.NewSpot.Discard.spot
            saveFailedTitle = ContributeKitStrings.NewSpot.SaveFailed.title

        case .edit:
            title = goesToCurators ? ContributeKitStrings.NewSpot.editTitle : ContributeKitStrings.NewSpot.directEditTitle
            submitLabel = goesToCurators ? ContributeKitStrings.NewSpot.A11y.sendEdit : ContributeKitStrings.NewSpot.A11y.saveEdit
            discardMessage = ContributeKitStrings.NewSpot.Discard.editMessage
            discardConfirm = ContributeKitStrings.NewSpot.Discard.edit
            saveFailedTitle = ContributeKitStrings.NewSpot.SaveFailed.editTitle

        case .review:
            title = ContributeKitStrings.ReviewEdit.title
            submitLabel = ContributeKitStrings.ReviewEdit.approve
            discardMessage = ContributeKitStrings.ReviewEdit.Discard.message
            discardConfirm = ContributeKitStrings.ReviewEdit.Discard.confirm
            saveFailedTitle = nil
        }
    }
}

extension NewSpotModel {
    var copy: NewSpotCopy {
        NewSpotCopy(mode: form.mode, goesToCurators: goesToCurators)
    }

    /// A new spot's button, naming where it goes.
    var submitTitle: String {
        if let destinationName {
            return ContributeKitStrings.NewSpot.Submit.collection(destinationName)
        }
        return goesToCurators ? ContributeKitStrings.NewSpot.Submit.publicMap : ContributeKitStrings.NewSpot.Submit.direct
    }
}
