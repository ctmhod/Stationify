/*
 * PlayerFragment.kt
 * Implements the PlayerFragment class
 * PlayerFragment is the fragment that hosts Transistor's list of stations and a player sheet
 *
 * This file is part of
 * TRANSISTOR - Radio App for Android
 *
 * Copyright (c) 2015-22 - Y20K.org
 * Licensed under the MIT-License
 * http://opensource.org/licenses/MIT
 */


package com.ctmhod.stationify

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.Activity.RESULT_OK
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Parcelable
import android.os.PowerManager
import android.os.ResultReceiver
import android.os.SystemClock
import android.provider.MediaStore
import android.provider.Settings
import android.support.v4.media.MediaBrowserCompat
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaControllerCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.view.Gravity
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageButton
import android.view.inputmethod.InputMethodManager
import android.widget.ProgressBar
import androidx.appcompat.widget.SearchView
import androidx.navigation.findNavController
import androidx.recyclerview.widget.LinearLayoutManager
import com.google.android.material.card.MaterialCardView
import com.google.android.material.textview.MaterialTextView
import android.widget.Toast
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.ActivityResult
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.core.net.toUri
import androidx.core.view.isGone
import androidx.fragment.app.Fragment
import androidx.lifecycle.Observer
import androidx.lifecycle.ViewModelProvider
import androidx.recyclerview.widget.ItemTouchHelper
import androidx.recyclerview.widget.RecyclerView
import kotlinx.coroutines.*
import com.ctmhod.stationify.collection.CollectionAdapter
import com.ctmhod.stationify.collection.CollectionViewModel
import com.ctmhod.stationify.core.Collection
import com.ctmhod.stationify.core.Station
import com.ctmhod.stationify.dialogs.YesNoDialog
import com.ctmhod.stationify.extensions.isActive
import com.ctmhod.stationify.helpers.*
import com.ctmhod.stationify.playback.PlayerController
import com.ctmhod.stationify.playback.PlayerService
import com.ctmhod.stationify.search.RadioBrowserResult
import com.ctmhod.stationify.search.RadioBrowserResultAdapter
import com.ctmhod.stationify.search.RadioBrowserSearch
import com.ctmhod.stationify.ui.LayoutHolder
import com.ctmhod.stationify.ui.PlayerState
import java.util.*
import kotlin.coroutines.CoroutineContext


/*
 * PlayerFragment class
 */
class PlayerFragment: Fragment(), CoroutineScope,
        RadioBrowserResultAdapter.RadioBrowserResultAdapterListener,
        RadioBrowserSearch.RadioBrowserSearchListener,
        CollectionAdapter.CollectionAdapterListener,
        YesNoDialog.YesNoDialogListener {

    /* Define log tag */
    private val TAG: String = LogHelper.makeLogTag(PlayerFragment::class.java)


    /* Main class variables */
    private lateinit var backgroundJob: Job
    private lateinit var mediaBrowser: MediaBrowserCompat
    private lateinit var collectionViewModel: CollectionViewModel
    private lateinit var layout: LayoutHolder
    private lateinit var collectionAdapter: CollectionAdapter
    private lateinit var playerController: PlayerController
    private var collection: Collection = Collection()
    private var playerServiceConnected: Boolean = false
    private var resumedOnStart: Boolean = false
    private var onboarding: Boolean = false
    private var station: Station = Station()
    private var playerState: PlayerState = PlayerState()
    private var listLayoutState: Parcelable? = null
    private var tempStationUuid: String = String()
    private lateinit var stationListView: View
    private lateinit var searchBoxCard: MaterialCardView
    private lateinit var searchBoxView: SearchView
    private var searchActive: Boolean = false
    private var lastPlayButtonTapTime: Long = 0L
    private var pendingPlaybackAfterBatteryPrompt: Pair<String, Int>? = null
    private var pendingPlaybackAfterNotifPrompt: Pair<String, Int>? = null
    private lateinit var searchResultsContainer: View
    private lateinit var searchProgress: ProgressBar
    private lateinit var searchNoResults: MaterialTextView
    private lateinit var searchResultsList: RecyclerView
    private lateinit var searchResultAdapter: RadioBrowserResultAdapter
    private lateinit var radioBrowserSearch: RadioBrowserSearch
    private var searchRunnable: Runnable? = null
    private var pendingPlayUuid: String = String()
    private val handler: Handler = Handler()


    /* Overrides coroutineContext variable */
    override val coroutineContext: CoroutineContext get() = backgroundJob + Dispatchers.Main


    /* Overrides onCreate from Fragment */
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // initialize background job
        backgroundJob = Job()

        // handle back press
        requireActivity().onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                // minimize player sheet - or if already minimized let activity handle back press
                if (isEnabled && !layout.minimizePlayerIfExpanded(activity as Context)) {
                    isEnabled = false
                    activity?.onBackPressed()
                }
            }
        })

        // create view model and observe changes in collection view model
        collectionViewModel = ViewModelProvider(this).get(CollectionViewModel::class.java)

        // create collection adapter
        collectionAdapter = CollectionAdapter(activity as Context, this as CollectionAdapter.CollectionAdapterListener)

        // Create MediaBrowserCompat
        mediaBrowser = MediaBrowserCompat(activity as Context, ComponentName(activity as Context, PlayerService::class.java), mediaBrowserConnectionCallback, null)

    }


    /* Overrides onCreate from Fragment*/
    override fun onCreateView(inflater: LayoutInflater, container: ViewGroup?, savedInstanceState: Bundle?): View? {

        // find views and set them up
        val rootView: View = inflater.inflate(R.layout.fragment_player, container, false);
        layout = LayoutHolder(rootView)
        initializeViews()
        setupSearchViews(rootView)

        // convert old stations (one-time import)
        if (PreferencesHelper.isHouseKeepingNecessary()) {
            if (ImportHelper.convertOldStations(activity as Context)) layout.toggleImportingStationViews()
            PreferencesHelper.saveHouseKeepingNecessaryState()
        }

        // hide action bar
        (activity as AppCompatActivity).supportActionBar?.hide()

        return rootView
    }


    /* Overrides onResume from Fragment */
    override fun onStart() {
        super.onStart()
        // connect to PlayerService
        mediaBrowser.connect()
    }


    /* Overrides onSaveInstanceState from Fragment */
    override fun onSaveInstanceState(outState: Bundle) {
        if (this::layout.isInitialized) {
            // save current state of station list
            listLayoutState = layout.layoutManager.onSaveInstanceState()
            outState.putParcelable(Keys.KEY_SAVE_INSTANCE_STATE_STATION_LIST, listLayoutState)
        }
        // always call the superclass so it can save the view hierarchy state
        super.onSaveInstanceState(outState)
    }


    /* Overrides onRestoreInstanceState from Activity */
    override fun onActivityCreated(savedInstanceState: Bundle?) {
        // always call the superclass so it can restore the view hierarchy
        super.onActivityCreated(savedInstanceState)
        // restore state of station list
        listLayoutState = savedInstanceState?.getParcelable(Keys.KEY_SAVE_INSTANCE_STATE_STATION_LIST)
    }


    /* Overrides onResume from Fragment */
    override fun onResume() {
        super.onResume()
        // assign volume buttons to music volume
        activity?.volumeControlStream = AudioManager.STREAM_MUSIC
        // try to recreate player state
        playerState = PreferencesHelper.loadPlayerState()
        // setup ui
        setupPlayer()
        setupList()
        // continue playback that was waiting for the battery permission prompt
        val pendingPlayback: Pair<String, Int>? = pendingPlaybackAfterBatteryPrompt
        if (pendingPlayback != null) {
            pendingPlaybackAfterBatteryPrompt = null
            playStation(pendingPlayback.first, pendingPlayback.second)
        }
    }


    /* Overrides onPause from Fragment */
    override fun onPause() {
        super.onPause()
        // save player state
        PreferencesHelper.savePlayerState(playerState)
        // stop receiving playback progress updates
        handler.removeCallbacks(periodicProgressUpdateRequestRunnable)

    }


    /* Overrides onStop from Fragment */
    override fun onStop() {
        super.onStop()
        // (see "stay in sync with the MediaSession")
        if (this::playerController.isInitialized) playerController.unregisterCallback(mediaControllerCallback)
        mediaBrowser.disconnect()
        playerServiceConnected = false
    }


    /* Register the ActivityResultLauncher */
    private val requestLoadImageLauncher =
        registerForActivityResult(StartActivityForResult(), this::requestLoadImageResult)

    /* Pass the activity result */
    private fun requestLoadImageResult(result: ActivityResult) {
        if (result.resultCode == RESULT_OK && result.data != null) {
            val imageUri: Uri? = result.data?.data
            if (imageUri != null) {
                collection = CollectionHelper.setStationImageWithStationUuid(activity as Context, collection, imageUri.toString(), tempStationUuid, imageManuallySet = true)
                tempStationUuid = String()
            }
        }
    }

    /* Register permission launcher */
    private val requestPermissionLauncher = registerForActivityResult(RequestPermission()) { isGranted: Boolean ->
        if (isGranted) {
            // permission granted
            pickImage()
        } else {
            // permission denied
            Toast.makeText(activity as Context, R.string.toastmessage_error_missing_storage_permission, Toast.LENGTH_LONG).show()
        }
    }


    /* Notification permission (Android 13+): playback continues either way, notification just stays hidden if denied */
    private val requestNotifPermissionLauncher = registerForActivityResult(RequestPermission()) {
        val pending: Pair<String, Int>? = pendingPlaybackAfterNotifPrompt
        pendingPlaybackAfterNotifPrompt = null
        if (pending != null) startPlaybackWithBatteryCheck(pending.first, pending.second)
    }




    /* Sets up the always-visible station search box and its result list */
    private fun setupSearchViews(rootView: View) {
        stationListView = rootView.findViewById(R.id.station_list)
        rootView.findViewById<ImageButton>(R.id.settings_button).setOnClickListener { it.findNavController().navigate(R.id.settings_destination) }
        searchBoxCard = rootView.findViewById(R.id.search_box_card)
        searchBoxView = rootView.findViewById(R.id.station_search_box_view)
        searchResultsContainer = rootView.findViewById(R.id.search_results_container)
        searchProgress = rootView.findViewById(R.id.search_request_progress_indicator)
        searchNoResults = rootView.findViewById(R.id.no_results_text_view)
        searchResultsList = rootView.findViewById(R.id.station_search_result_list)

        searchResultAdapter = RadioBrowserResultAdapter(this as RadioBrowserResultAdapter.RadioBrowserResultAdapterListener, arrayOf())
        searchResultsList.layoutManager = LinearLayoutManager(activity as Context)
        searchResultsList.adapter = searchResultAdapter

        radioBrowserSearch = RadioBrowserSearch(this as RadioBrowserSearch.RadioBrowserSearchListener)

        // while the search box is focused (keyboard open) on the empty home, show only the centered waves + headline
        searchBoxView.setOnQueryTextFocusChangeListener { _, hasFocus ->
            if (onboarding) layout.setOnboardingSearchMode(hasFocus)
        }

        searchBoxView.setOnQueryTextListener(object : SearchView.OnQueryTextListener {
            override fun onQueryTextSubmit(query: String?): Boolean {
                runStationSearch(query)
                return true
            }
            override fun onQueryTextChange(newText: String?): Boolean {
                searchRunnable?.let { handler.removeCallbacks(it) }
                val runnable = Runnable { runStationSearch(newText) }
                searchRunnable = runnable
                handler.postDelayed(runnable, 500)
                return true
            }
        })
    }


    /* Starts playback of a station (waits for the service if needed) */
    private fun playStation(stationUuid: String, playbackState: Int) {
        if (playerServiceConnected && this@PlayerFragment::playerController.isInitialized) {
            togglePlayback(true, stationUuid, playbackState)
        } else {
            pendingPlayUuid = stationUuid
        }
    }


    /* Asks for the unrestricted battery permission before the first playback, then plays */
    private fun startPlaybackWithBatteryCheck(stationUuid: String, playbackState: Int) {
        if (android.os.Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(activity as Context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            pendingPlaybackAfterNotifPrompt = Pair(stationUuid, playbackState)
            requestNotifPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
            return
        }
        val powerManager: PowerManager = (activity as Context).getSystemService(Context.POWER_SERVICE) as PowerManager
        if (powerManager.isIgnoringBatteryOptimizations((activity as Context).packageName)) {
            playStation(stationUuid, playbackState)
        } else {
            pendingPlaybackAfterBatteryPrompt = Pair(stationUuid, playbackState)
            startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:${(activity as Context).packageName}")))
        }
    }


    /* Runs a search request against the radio browser directory */
    private fun runStationSearch(query: String?) {
        val searchString: String = query?.trim() ?: String()
        if (searchString.length < 2) {
            searchActive = false
            searchResultsContainer.isGone = true
                return
        }
        searchActive = true
        searchResultsContainer.isGone = false
        searchProgress.isGone = false
        searchNoResults.isGone = true
        radioBrowserSearch.searchStation(activity as Context, searchString, Keys.SEARCH_TYPE_BY_KEYWORD)
    }


    /* Overrides onRadioBrowserSearchResults from RadioBrowserSearchListener */
    override fun onRadioBrowserSearchResults(results: Array<RadioBrowserResult>) {
        searchProgress.isGone = true
        searchNoResults.isGone = results.isNotEmpty()
        searchResultAdapter.searchResults = results
        searchResultAdapter.notifyDataSetChanged()
    }


    /* Overrides onSearchResultTapped from RadioBrowserResultAdapterListener */
    override fun onSearchResultTapped(radioBrowserResult: RadioBrowserResult) {
        // hide keyboard and search results
        val imm: InputMethodManager = (activity as Context).getSystemService(Activity.INPUT_METHOD_SERVICE) as InputMethodManager
        imm.hideSoftInputFromWindow(searchBoxView.windowToken, 0)
        searchActive = false
        searchResultsContainer.isGone = true
        searchBoxView.setQuery(String(), false)
        searchBoxView.clearFocus()
        // add station to collection and play it
        val newStation: Station = radioBrowserResult.toStation()
        if (newStation.radioBrowserStationUuid.isNotEmpty()) {
            launch {
                // detect the stream content type - bounded, so a hanging stream server cannot freeze the add
                val contentType: NetworkHelper.ContentType? = withTimeoutOrNull(Keys.STREAM_DETECTION_TIMEOUT_MS) {
                    withContext(Dispatchers.IO) { NetworkHelper.detectContentType(newStation.getStreamUri()) }
                }
                if (contentType == null) {
                    LogHelper.w(TAG, "Stream content type detection timed out - falling back to the radio-browser codec.")
                } else if (contentType.type == Keys.MIME_TYPE_UNSUPPORTED) {
                    LogHelper.w(TAG, "Stream content type detection failed - falling back to the radio-browser codec.")
                }
                newStation.streamContent = if (contentType == null || contentType.type == Keys.MIME_TYPE_UNSUPPORTED) guessStreamContent(radioBrowserResult) else contentType.type
                collection = CollectionHelper.addStation(activity as Context, collection, newStation)
                // ask for the battery permission first, then start playback of the new station
                startPlaybackWithBatteryCheck(newStation.uuid, playerState.playbackState)
            }
        }
    }



    /* Guesses the stream content type from the radio-browser result - used when the server does not answer the detection request in time */
    private fun guessStreamContent(radioBrowserResult: RadioBrowserResult): String {
        val streamAddress: String = radioBrowserResult.url_resolved.lowercase(Locale.getDefault())
        if (streamAddress.endsWith(".m3u8")) return Keys.MIME_TYPE_HLS
        return when (radioBrowserResult.codec?.uppercase(Locale.getDefault())) {
            "AAC", "AAC+" -> "audio/aac"
            "OGG", "OPUS", "VORBIS" -> "audio/ogg"
            // MP3 and everything else: the progressive media source auto-detects the real stream type
            else -> Keys.MIME_TYPE_MPEG
        }
    }


    /* Overrides onPlayButtonTapped from CollectionAdapterListener */
    override fun onPlayButtonTapped(stationUuid: String, playbackState: Int) {
        // ignore rapid repeat taps - the player state needs a moment to catch up, otherwise the button icon flip-flops
        val now: Long = SystemClock.elapsedRealtime()
        if (now - lastPlayButtonTapTime < Keys.PLAY_BUTTON_TAP_DEBOUNCE) return
        lastPlayButtonTapTime = now
        when (playbackState) {
            // PLAYER STATE: PLAYING or BUFFERING
            PlaybackStateCompat.STATE_PLAYING, PlaybackStateCompat.STATE_BUFFERING-> {
                // stop playback
                togglePlayback(false, stationUuid, playbackState)
            }
            // PLAYER STATE: NOT PLAYING
            else -> {
                // ask for the battery permission first, then start playback
                startPlaybackWithBatteryCheck(stationUuid, playbackState)
            }
        }
    }


    /* Overrides onChangeImageButtonTapped from CollectionAdapterListener */
    override fun onChangeImageButtonTapped(stationUuid: String) {
        tempStationUuid = stationUuid
        pickImage()
    }


    /* Overrides onYesNoDialog from YesNoDialogListener */
    override fun onYesNoDialog(type: Int, dialogResult: Boolean, payload: Int, payloadString: String) {
        super.onYesNoDialog(type, dialogResult, payload, payloadString)
        when (type) {
            // handle result of remove dialog
            Keys.DIALOG_REMOVE_STATION -> {
                when (dialogResult) {
                    // user tapped remove station
                    true -> collectionAdapter.removeStation(activity as Context, payload)
                    // user tapped cancel
                    false -> collectionAdapter.notifyItemChanged(payload)
                }
            }
            // handle result from the restore collection dialog
            Keys.DIALOG_RESTORE_COLLECTION -> {
                when (dialogResult) {
                    // user tapped restore
                    true -> BackupHelper.restore(activity as Context, payloadString.toUri())
                    // user tapped cancel
                    false -> { /* do nothing */ }
                }
            }
        }
    }


    /* Sets up views and connects tap listeners - first run */
    private fun initializeViews() {
        // set adapter data source
        layout.recyclerView.adapter = collectionAdapter

        // enable swipe to delete
        val swipeToDeleteHandler = object : UiHelper.SwipeToDeleteCallback(activity as Context) {
            override fun onSwiped(viewHolder: RecyclerView.ViewHolder, direction: Int) {
                // ask user
                val adapterPosition: Int = viewHolder.adapterPosition
                val dialogMessage: String = "${getString(R.string.dialog_yes_no_message_remove_station)}\n\n- ${collection.stations[adapterPosition].name}"
                YesNoDialog(this@PlayerFragment as YesNoDialog.YesNoDialogListener).show(context = activity as Context, type = Keys.DIALOG_REMOVE_STATION, messageString = dialogMessage, yesButton = R.string.dialog_yes_no_positive_button_remove_station, payload = adapterPosition)
            }
        }
        val swipeToDeleteItemTouchHelper = ItemTouchHelper(swipeToDeleteHandler)
        swipeToDeleteItemTouchHelper.attachToRecyclerView(layout.recyclerView)

        // enable swipe to mark starred
        val swipeToMarkStarredHandler = object : UiHelper.SwipeToMarkStarredCallback(activity as Context) {
            override fun onSwiped(viewHolder: RecyclerView.ViewHolder, direction: Int) {
                // mark card starred
                val adapterPosition: Int = viewHolder.bindingAdapterPosition
                collectionAdapter.toggleStarredStation(activity as Context, adapterPosition)
            }
        }
        val swipeToMarkStarredItemTouchHelper = ItemTouchHelper(swipeToMarkStarredHandler)
        swipeToMarkStarredItemTouchHelper.attachToRecyclerView(layout.recyclerView)

        // set up sleep timer start button
        layout.sheetSleepTimerStartButtonView.setOnClickListener {
            val playbackState: PlaybackStateCompat = playerController.getPlaybackState()
            when (playbackState.isActive) {
                true -> playerController.startSleepTimer()
                false -> Toast.makeText(activity as Context, R.string.toastmessage_sleep_timer_unable_to_start, Toast.LENGTH_LONG).show()
            }
        }

        // set up sleep timer cancel button
        layout.sheetSleepTimerCancelButtonView.setOnClickListener {
            playerController.cancelSleepTimer()
            layout.sleepTimerRunningViews.isGone = true
        }

    }


    /* Builds playback controls - used after connected to player service */
    @SuppressLint("ClickableViewAccessibility") // it is probably okay to suppress this warning - the OnTouchListener on the time played view does only toggle the time duration / remaining display
    private fun buildPlaybackControls() {

        // get player state
        playerState = PreferencesHelper.loadPlayerState()

        // main play/pause button
        layout.playButtonView.setOnClickListener {
            onPlayButtonTapped(playerState.stationUuid, playerState.playbackState)
            //onPlayButtonTapped(playerState.stationUuid, playerController.getPlaybackState().state) // todo remove
        }

        // register a callback to stay in sync
        playerController.registerCallback(mediaControllerCallback)
    }


    /* Sets up the player */
    private fun setupPlayer() {
        layout.togglePlayButton(playerState.playbackState)
        var station: Station = Station()
        if (playerState.stationUuid.isNotEmpty()) {
            // get station from player state
            station = CollectionHelper.getStation(collection, playerState.stationUuid)
        } else if (collection.stations.isNotEmpty()) {
            // fallback: get first station
            station = collection.stations[0]
            playerState.stationUuid = station.uuid
        }
        layout.updatePlayerViews(activity as Context, station, playerState.playbackState)
    }


    /* Sets up state of list station list */
    private fun setupList() {
        if (listLayoutState != null) {
            layout.layoutManager.onRestoreInstanceState(listLayoutState)
        }
    }


    /* Starts / pauses playback */
    private fun togglePlayback(startPlayback: Boolean, stationUuid: String, playbackState: Int) {
        playerState.stationUuid = stationUuid
        playerState.playbackState = playbackState // = current state BEFORE desired startPlayback action
        // setup ui
        var station: Station = CollectionHelper.getStation(collection, playerState.stationUuid)
        if (!station.isValid() && collection.stations.isNotEmpty()) station = collection.stations[0]
        layout.updatePlayerViews(activity as Context, station, playerState.playbackState)
        // start / stop playback - flip the button right away so the tap visibly registers;
        // the real playback state from the service refines it once it arrives
        when (startPlayback) {
            true -> {
                // optimistic: count as playing from this tap on, so a second tap stops and duplicate state updates are ignored
                playerState.playbackState = PlaybackStateCompat.STATE_BUFFERING
                layout.animatePlaybackButtonStateTransition(activity as Context, PlaybackStateCompat.STATE_BUFFERING)
                playerController.play(station.uuid)
            }
            false -> {
                playerState.playbackState = PlaybackStateCompat.STATE_STOPPED
                layout.animatePlaybackButtonStateTransition(activity as Context, PlaybackStateCompat.STATE_STOPPED)
                playerController.stop()
            }
        }
    }


    /* Check permissions and start image picker */
    private fun pickImage() {
        val storagePermission: String = if (android.os.Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_IMAGES else Manifest.permission.READ_EXTERNAL_STORAGE
        if (ContextCompat.checkSelfPermission(activity as Context, storagePermission) != PackageManager.PERMISSION_GRANTED) {
            // storage permission not granted - request permission
            requestPermissionLauncher.launch(storagePermission)
        } else {
            // permission READ_EXTERNAL_STORAGE granted - get system picker for images
            val pickImageIntent = Intent(Intent.ACTION_PICK, MediaStore.Images.Media.EXTERNAL_CONTENT_URI)
            try {
                requestLoadImageLauncher.launch(pickImageIntent)
            } catch (e: Exception) {
                LogHelper.e(TAG, "Unable to select image. Probably no image picker available.")
                Toast.makeText(context, R.string.toastalert_no_image_picker, Toast.LENGTH_LONG).show()
            }
        }
    }


    /* Handles this activity's start intent */
    private fun handleStartIntent() {
        if ((activity as Activity).intent.action != null) {
            when ((activity as Activity).intent.action) {
                Keys.ACTION_SHOW_PLAYER -> handleShowPlayer()
                Intent.ACTION_VIEW -> handleViewIntent()
                Keys.ACTION_START_PLAYER_SERVICE -> handleStartPlayer()
            }
        }
        // clear intent action to prevent double calls
        (activity as Activity).intent.action = ""
    }


    /* Handles ACTION_SHOW_PLAYER request from notification */
    private fun handleShowPlayer() {
        LogHelper.i(TAG, "Tap on notification registered.")
        // todo implement
    }


    /* Handles ACTION_VIEW request to add Station */
    private fun handleViewIntent() {
        val contentUri: Uri? = (activity as Activity).intent.data
        if (contentUri != null) {
            val scheme: String = contentUri.scheme ?: String()
            if (scheme.startsWith("http")) DownloadHelper.downloadPlaylists(activity as Context, arrayOf(contentUri.toString()))
        }
    }

    /* Handles START_PLAYER_SERVICE request from App Shortcut */
    private fun handleStartPlayer() {
        val intent: Intent = (activity as Activity).intent
        if (intent.hasExtra(Keys.EXTRA_START_LAST_PLAYED_STATION)) {
            playerController.play(playerState.stationUuid)
        } else if (intent.hasExtra(Keys.EXTRA_STATION_UUID)) {
            val uuid: String = intent.getStringExtra(Keys.EXTRA_STATION_UUID) ?: String()
            playerController.play(uuid)
        } else if (intent.hasExtra(Keys.EXTRA_STREAM_URI)) {
            val streamUri: String = intent.getStringExtra(Keys.EXTRA_STREAM_URI) ?: String()
            playerController.playStreamDirectly(streamUri)
        }
    }


    /* Toggle periodic request of playback position from player service */
    private fun togglePeriodicProgressUpdateRequest(playbackState: PlaybackStateCompat) {
        when (playbackState.isActive) {
            true -> {
                handler.removeCallbacks(periodicProgressUpdateRequestRunnable)
                handler.postDelayed(periodicProgressUpdateRequestRunnable, 0)
            }
            false -> {
                handler.removeCallbacks(periodicProgressUpdateRequestRunnable)
                layout.sleepTimerRunningViews.isGone = true
            }
        }
    }


    /* Observe view model of collection of stations */
    private fun observeCollectionViewModel() {
        collectionViewModel.collectionLiveData.observe(this, Observer<Collection> { it ->
            // update collection
            collection = it
            // updates current station in player views
            playerState = PreferencesHelper.loadPlayerState()
            // toggle onboarding layout
            onboarding = layout.toggleOnboarding(activity as Context, collection.stations.size)
            // re-apply the search-mode view state (focused search box = centered waves without step cards)
            if (onboarding) layout.setOnboardingSearchMode(searchBoxView.hasFocus())
                // get station
            station = CollectionHelper.getStation(collection, playerState.stationUuid)
            // fallback: use first station, if the station from the player state is gone (e.g. removed while playing)
            if (!station.isValid() && collection.stations.isNotEmpty()) station = collection.stations[0]
            // update player views
            layout.updatePlayerViews(activity as Context, station, playerState.playbackState)
            // handle start intent
            handleStartIntent()
            // handle navigation arguments
            handleNavigationArguments()
        })
        collectionViewModel.collectionSizeLiveData.observe(this, Observer<Int> { it ->
            // size of collection changed
            CollectionHelper.exportCollectionM3u(activity as Context, collection)
        })
    }


    /* Handles arguments handed over by navigation (from SettingsFragment) */
    private fun handleNavigationArguments() {
        // get arguments
        val updateCollection: Boolean = arguments?.getBoolean(Keys.ARG_UPDATE_COLLECTION, false) ?: false
        val updateStationImages: Boolean = arguments?.getBoolean(Keys.ARG_UPDATE_IMAGES, false) ?: false
        val restoreCollectionFileString: String? = arguments?.getString(Keys.ARG_RESTORE_COLLECTION)

        if (updateCollection) {
            arguments?.putBoolean(Keys.ARG_UPDATE_COLLECTION, false)
            val updateHelper: UpdateHelper = UpdateHelper(activity as Context, collectionAdapter, collection)
            updateHelper.updateCollection()
        }
        if (updateStationImages) {
            arguments?.putBoolean(Keys.ARG_UPDATE_IMAGES, false)
            DownloadHelper.updateStationImages(activity as Context)
        }
        if (!restoreCollectionFileString.isNullOrEmpty()) {
            arguments?.putString(Keys.ARG_RESTORE_COLLECTION, null)
            when (collection.stations.isNotEmpty()) {
                true -> {
                    YesNoDialog(this as YesNoDialog.YesNoDialogListener).show(
                        context = activity as Context,
                        type = Keys.DIALOG_RESTORE_COLLECTION,
                        messageString = "Replace current collection radio stations with the radio station from backup?",
                        payloadString = restoreCollectionFileString
                    )
                }
                false -> {
                    BackupHelper.restore(activity as Context, restoreCollectionFileString.toUri())
                }
            }
        }
    }


    /*
     * Defines callbacks for media browser service connection
     */
    private val mediaBrowserConnectionCallback = object : MediaBrowserCompat.ConnectionCallback() {
        override fun onConnected() {
            // get the token for the MediaSession
            mediaBrowser.sessionToken.also { token ->
                // create a MediaControllerCompat
                val mediaController = MediaControllerCompat(activity as Context, token)
                // save the controller
                MediaControllerCompat.setMediaController(activity as Activity, mediaController)
                // initialize playerController
                playerController = PlayerController(mediaController)
            }
            playerServiceConnected = true

            mediaBrowser.subscribe(Keys.MEDIA_BROWSER_ROOT, mediaBrowserSubscriptionCallback)

            // finish building the UI
            buildPlaybackControls()

            if (playerState.playbackState == PlaybackStateCompat.STATE_PLAYING) {
                // start requesting continuous progess updates
                handler.removeCallbacks(periodicProgressUpdateRequestRunnable)
                handler.postDelayed(periodicProgressUpdateRequestRunnable, 0)
            }

            // begin looking for changes in collection
            observeCollectionViewModel()

            // start playback if a search result was tapped before the service connected
            if (pendingPlayUuid.isNotEmpty()) {
                togglePlayback(true, pendingPlayUuid, PlaybackStateCompat.STATE_NONE)
                pendingPlayUuid = String()
            }

            // resume playback of the last station if enabled and it was playing when the app was closed -
            // but NOT when the player service is already playing/buffering it (e.g. app re-opened or back from
            // Settings): re-sending play() would restart the stream from the beginning
            val serviceAlreadyPlaying: Boolean = MediaControllerCompat.getMediaController(activity as Activity)?.playbackState?.let {
                it.state == PlaybackStateCompat.STATE_PLAYING || it.state == PlaybackStateCompat.STATE_BUFFERING
            } ?: false
            if (!resumedOnStart && pendingPlayUuid.isEmpty() && !serviceAlreadyPlaying
                    && PreferencesHelper.loadAutoResume()
                    && playerState.stationUuid.isNotEmpty()
                    && playerState.playbackState == PlaybackStateCompat.STATE_PLAYING) {
                resumedOnStart = true
                playerController.play(playerState.stationUuid)
            }
        }

        override fun onConnectionSuspended() {
            playerServiceConnected = false
            // service has crashed. Disable transport controls until it automatically reconnects
        }

        override fun onConnectionFailed() {
            playerServiceConnected = false
            // service has refused our connection
        }
    }
    /*
     * End of callback
     */


    /*
     * Defines callbacks for media browser service subscription
     */
    private val mediaBrowserSubscriptionCallback = object : MediaBrowserCompat.SubscriptionCallback() {
        override fun onChildrenLoaded(parentId: String, children: MutableList<MediaBrowserCompat.MediaItem>) {
            super.onChildrenLoaded(parentId, children)
        }

        override fun onError(parentId: String) {
            super.onError(parentId)
        }
    }
    /*
     * End of callback
     */


    /*
     * Defines callbacks for state changes of player service
     */
    private var mediaControllerCallback = object : MediaControllerCompat.Callback() {

        override fun onSessionReady() {
            LogHelper.d(TAG, "Session ready. Update UI.")
        }

        override fun onMetadataChanged(metadata: MediaMetadataCompat?) {
            LogHelper.d(TAG, "Metadata changed. Update UI.")
        }

        override fun onPlaybackStateChanged(playbackState: PlaybackStateCompat) {
            LogHelper.d(TAG, "Playback State changed. Update UI.")
            // ignore duplicate state updates - re-animating the button for the same state makes it flicker
            if (playbackState.state == playerState.playbackState) return
            playerState.playbackState = playbackState.state
            layout.animatePlaybackButtonStateTransition(activity as Context, playbackState.state)
            togglePeriodicProgressUpdateRequest(playbackState)
        }

        override fun onSessionDestroyed() {
            super.onSessionDestroyed()
            mediaBrowserConnectionCallback.onConnectionSuspended()
        }
    }
    /*
     * End of callback
     */


    /*
     * Runnable: Periodically requests playback position (and sleep timer if running)
     */
    private val periodicProgressUpdateRequestRunnable: Runnable = object : Runnable {
        override fun run() {
            // request current playback position
            if (this@PlayerFragment::playerController.isInitialized) playerController.requestProgressUpdate(resultReceiver)
            // use the handler to start runnable again after specified delay
            handler.postDelayed(this, 500)
        }
    }
    /*
     * End of declaration
     */


    /*
     * ResultReceiver: Handles results from commands send to player
     */
    var resultReceiver: ResultReceiver = object: ResultReceiver(Handler()) {
        override fun onReceiveResult(resultCode: Int, resultData: Bundle?) {
            when (resultCode) {
                Keys.RESULT_CODE_PERIODIC_PROGRESS_UPDATE -> {
                    if (resultData != null && resultData.containsKey(Keys.RESULT_DATA_METADATA)) {
                        layout.updateMetadata(resultData.getStringArrayList(Keys.RESULT_DATA_METADATA) ?: mutableListOf(), station.name, playerState.playbackState)
                    }
                    if (resultData != null && resultData.containsKey(Keys.RESULT_DATA_SLEEP_TIMER_REMAINING)) {
                        layout.updateSleepTimer(activity as Context, resultData.getLong(Keys.RESULT_DATA_SLEEP_TIMER_REMAINING, 0L))
                    }
                }
            }
        }
    }
    /*
     * End of ResultReceiver
     */

}
