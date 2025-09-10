function MMC_Analysis_Tool_Final
    % Create main figure window
    fig = figure('Name', 'MMC Steady-State Analysis Tool (Fixed-MVA Nameplate)', ...
                'NumberTitle', 'off', ...
                'Position', [100, 100, 1500, 900], ...
                'MenuBar', 'none', ...
                'ToolBar', 'none', ...
                'Color', [0.94 0.94 0.94]);
    
    % Initialize handles
    handles = struct();
    handles.fig = fig;
    handles.realTimeUpdate = true;
    handles.dragActive = false;
    handles.dragPoint = [];
    handles.lastUpdateTime = 0;
    handles.updateInterval = 0.2;
    handles.lastDragTime = 0;
    handles.updatingGridCurrent = false;
    handles.updatingReactivePower = false;
    handles.programmaticUpdate = false;
    handles.safeLimits = struct();          % numeric safe intervals
    handles.safeLimitInfo = struct();       % textual reasons / governing limits
    handles.opPlaneFig = [];                % pop-out figure handle
    handles.opPlaneAxesLarge = [];          % pop-out axes
    handles.PQ_boundary_V_plot_large = [];
    handles.PQ_boundary_C_plot_large = [];
    handles.PQ_rated_circle_large = [];
    handles.dragPoint_large = [];
    handles.violationMarker_large = [];
    handles.powerPlaneAlert_large = [];
    handles.dragSource = 'main';            % 'main' or 'large' for dragging origin
    % legend placeholders for violation types (main & large)
    handles.legViolationCurrent = [];
    handles.legViolationVoltage = [];
    handles.legViolationBoth    = [];
    handles.legViolationCurrent_large = [];
    handles.legViolationVoltage_large = [];
    handles.legViolationBoth_large    = [];
    
    % Default parameters (steady-state, ideal, modulation m=1)
    handles.defaultParams = struct(...
        'acVoltage', 360, 'dcVoltage', 640, 'powerRating', 1265, ...  % |S| nameplate (MVA) - FIXED basis
        'vacNominal', 400, ...                                        % still displayed, but not used in current limit now
        'numSMs', 350, 'smCap', 11, 'armInd', 42.4, ...
        'filterRes', 0.455, 'filterInd', 58.7, ...
        'pActive', 600, 'pReactive', 150);
    
    % Create panels
    handles.paramPanel = uipanel('Title', 'Parameters', 'Position', [0.01, 0.02, 0.2, 0.98], ...
                        'Background', [0.94 0.94 0.94], ...
                        'FontWeight', 'bold', 'FontSize', 10);
    handles.resultsPanel = uipanel('Title', 'Results', 'Position', [0.22, 0.02, 0.77, 0.98], ...
                          'BackgroundColor', [0.94 0.94 0.94], ...
                          'FontWeight', 'bold', 'FontSize', 10);
    
    % Create UI controls
    createParameterInputs(handles.paramPanel);
    createResultsDisplay(handles.resultsPanel);
    
    % Buttons on the parameter panel
    handles.errorLight = uicontrol('Parent', handles.paramPanel, 'Style', 'pushbutton', ...
              'Position', [25, 90, 120, 25], 'String', '! ALERT !', ...
              'BackgroundColor', [0.8 0.8 0.8], 'Enable', 'off', ...
              'FontWeight', 'bold', 'FontSize', 10);

    handles.exportButton = uicontrol('Style', 'pushbutton', 'String', '<html><center>EXPORT RESULTS<br>(PNG)</center></html>', ...
              'Position', [25, 45, 120, 40], 'Parent', handles.paramPanel, ...
              'Callback', @exportResults, 'BackgroundColor', [0.85 0.75 1], ...
              'FontWeight', 'bold', 'FontSize', 10);
    
    handles.saveButton = uicontrol('Style', 'pushbutton', 'String', 'SAVE CONFIG', ...
              'Position', [25, 15, 120, 25], 'Parent', handles.paramPanel, ...
              'Callback', @saveConfig, 'BackgroundColor', [0.8 0.9 0.8], ...
              'FontWeight', 'bold', 'FontSize', 10, 'Tooltip', 'Save all current settings to a MAT file');

    handles.resetButton = uicontrol('Style', 'pushbutton', 'String', 'RESET', ...
              'Position', [150, 90, 120, 25], 'Parent', handles.paramPanel, ...
              'Callback', @resetParameters, 'BackgroundColor', [0.5 0.7 0.9], ...
              'FontWeight', 'bold', 'FontSize', 10);

    % NEW: Boundary PREVIEW first; export from that window
    handles.exportExcelButton = uicontrol('Style', 'pushbutton', 'String', '<html><center>BOUNDARY<br/>(PREVIEW & EXPORT)</center></html>', ...
              'Position', [150, 45, 120, 40], 'Parent', handles.paramPanel, ...
              'Callback', @openBoundaryPreview, 'BackgroundColor', [0.75 0.85 1], ...
              'FontWeight', 'bold', 'FontSize', 10, 'Tooltip', 'Preview S-φ max points + PQ boundary; export to Excel from the preview window');
    
    handles.loadButton = uicontrol('Style', 'pushbutton', 'String', 'LOAD CONFIG', ...
              'Position', [150, 15, 120, 25], 'Parent', handles.paramPanel, ...
              'Callback', @loadConfig, 'BackgroundColor', [0.9 0.85 0.8], ...
              'FontWeight', 'bold', 'FontSize', 10, 'Tooltip', 'Load a previously saved configuration');

    % Set up drag callbacks (global to the figure)
    set(fig, 'WindowButtonMotionFcn', @draggingFcn);
    set(fig, 'WindowButtonUpFcn', @stopDrag);
    guidata(fig, handles);
    
    % Initial calculations
    updateAllSafeZones(handles);
    runAnalysis();
    
    %% Nested Functions %%
    function createParameterInputs(parent)
        % System Parameters
        uicontrol('Parent', parent, 'Style', 'text', 'String', 'System Parameters', ...
                  'Position', [20, 850, 200, 20], 'FontWeight', 'bold', ...
                  'BackgroundColor', [0.94 0.94 0.94], 'FontSize', 10);
        createSliderControl('AC Grid Voltage (kV):', 'acVoltage', 100, 800, 27, 830, ...
            'Line-to-line RMS voltage. Must satisfy: Vac ≤ m·Vdc·√(3/8)');
        createSliderControl('DC Grid Voltage (kV):', 'dcVoltage', 200, 1600, 27, 780, ...
            'DC link voltage. Must satisfy: Vdc ≥ Vac·√(8/3)/m');

        % Nameplate / nominal voltage (kept for info; not used in current limit here)
        createSliderControl('Nameplate voltage (kV):', 'vacNominal', 100, 800, 27, 729, ...
            'Nominal V_LL (informational)');

        % |S| Rating (MVA) – fixed basis
        createSliderControl('|S| Rating (MVA):', 'powerRating', 100, 5000, 27, 683, ...
            'Nameplate |S|. In this mode, the rated circle is fixed at |S| (independent of Vac).');

        % Current Control
        uicontrol('Parent', parent, 'Style', 'text', 'String', 'Current Control', ...
                  'Position', [27, 630, 200, 20], 'FontWeight', 'bold', ...
                  'BackgroundColor', [0.94 0.94 0.94], 'FontSize', 10);
        uicontrol('Parent', parent, 'Style', 'text', 'String', 'Grid Current (kA RMS):', ...
                  'Position', [27, 615, 150, 20], 'FontSize', 9, 'BackgroundColor', [0.94 0.94 0.94]);
        handles.gridCurrent = uicontrol('Parent', parent, 'Style', 'edit', 'Position', [180, 617, 80, 20], 'String', '0', ...
                  'FontSize', 9, 'BackgroundColor', [1 1 1], 'Callback', @(s,e) updateGridCurrent(s, str2double(get(s,'String'))));
        handles.gridCurrentSliderAxes = axes('Parent', parent, 'Units', 'pixels', 'Position', [27, 590, 240, 20], ...
            'XLim', [0 5], 'YLim', [0 1], 'XTick', [], 'YTick', [], 'Box', 'on', 'HitTest', 'off');
        handles.gridCurrentSafeZone = patch(handles.gridCurrentSliderAxes, [0 0 0 0], [0 1 1 0], 'g', ...
            'FaceAlpha', 0.3, 'EdgeColor', 'none', 'HitTest', 'off');
        uistack(handles.gridCurrentSafeZone, 'bottom');
        handles.gridCurrent_slider = uicontrol('Parent', parent, 'Style', 'slider', 'Position', [27, 590, 240, 20], ...
                  'Min', 0, 'Max', 5, 'Value', 0, 'SliderStep', [0.01, 0.1]);
        addlistener(handles.gridCurrent_slider, 'ContinuousValueChange', @(s,e) updateGridCurrent(s, get(s,'Value')));
        set(handles.gridCurrent_slider, 'Callback', @(s,e) updateGridCurrent(s, get(s,'Value')));
        handles.gridCurrentSafeRange = uicontrol('Parent', parent, 'Style', 'text', 'Position', [27, 575, 240, 15], ...
                  'String', 'Safe range: 0 to 0 kA', 'FontSize', 8, 'BackgroundColor', [0.94 0.94 0.94], ...
                  'HorizontalAlignment', 'left', 'ForegroundColor', [0 0.5 0]);
        handles.pfSignToggle = uicontrol('Parent', parent, 'Style', 'togglebutton', 'String', 'LAGGING (Q+)', ...
                  'Position', [27, 550, 240, 25], 'Value', 1, 'BackgroundColor', [0.2 0.6 1], 'ForegroundColor', [1 1 1], ...
                  'FontWeight', 'bold', 'Callback', @togglePowerFactorSign, 'UserData', 1);
        
        % MMC Parameters
        uicontrol('Parent', parent, 'Style', 'text', 'String', 'MMC Parameters', ...
                  'Position', [27, 530, 200, 20], 'FontWeight', 'bold', 'BackgroundColor', [0.94 0.94 0.94], 'FontSize', 10);
        createSliderControl('Submodules per Arm:', 'numSMs', 10, 500, 27, 515, ...
            'Number of submodules. Min depends on Vdc (Vdc / 2kV per SM)');
        createSliderControl('SM Capacitance (mF):', 'smCap', 1, 50, 27, 465, ...
            'Submodule capacitor. Min depends on Power, Vdc, and N to limit ripple');
        createSliderControl('Arm Inductance (mH):', 'armInd', 1, 200, 27, 415, ...
            'Arm inductor. Range depends on Vdc (min) and power flow (max)');
        
        % Capacitor drift toggle
        handles.capacitorDriftToggle = uicontrol('Parent', parent, 'Style', 'checkbox', 'String', 'Show Capacitor Voltage Drift', ...
                  'Position', [27, 365, 240, 15], 'Value', 0, 'BackgroundColor', [0.94 0.94 0.94], ...
                  'Callback', @(src,evt) runAnalysis());
        
        % Filter Parameters
        uicontrol('Parent', parent, 'Style', 'text', 'String', 'Filter Parameters', ...
                  'Position', [27, 345, 200, 20], 'FontWeight', 'bold', 'BackgroundColor', [0.94 0.94 0.94], 'FontSize', 10);
        createSliderControl('Filter Resistance (Ohm):', 'filterRes', 0.01, 20, 27, 330, ...
            'Grid filter resistance. Max depends on Power Rating and Grid Current to limit losses');
        createSliderControl('Filter Inductance (mH):', 'filterInd', 0.1, 1000, 27, 280, ...
            'Grid filter inductance. Max depends on Vac and Grid Current to limit voltage drop');
        
        % Operating Conditions
        uicontrol('Parent', parent, 'Style', 'text', 'String', 'Operating Conditions', ...
                  'Position', [27, 230, 200, 20], 'FontWeight', 'bold', 'BackgroundColor', [0.94 0.94 0.94], 'FontSize', 10);
        createSliderControl('Active Power (MW):', 'pActive', -5000, 5000, 27, 215, ...
            'Real power flow (+ = inverter, - = rectifier). Limited by Current & Voltage');
        createSliderControl('Reactive Power (MVAr):', 'pReactive', -5000, 5000, 27, 165, ...
            'Reactive power flow. Limited by Current & Voltage');
        
        function createSliderControl(label, tag, minVal, maxVal, xPos, yPos, tooltipText)
            step = (maxVal - minVal)/1000;
            uicontrol('Parent', parent, 'Style', 'text', 'String', label, 'Position', [xPos, yPos, 150, 20], ...
                'FontSize', 9, 'BackgroundColor', [0.94 0.94 0.94], 'Tooltip', tooltipText);
            handles.(tag) = uicontrol('Parent', parent, 'Style', 'edit', 'Position', [xPos+160, yPos, 80, 20], ...
                'String', num2str(handles.defaultParams.(tag)), 'Callback', @(s,e) updateParameter(tag, str2double(get(s,'String'))), ...
                'FontSize', 9, 'BackgroundColor', [1 1 1], 'Tooltip', tooltipText);
            sliderAxes = axes('Parent', parent, 'Units', 'pixels', 'Position', [xPos, yPos-20, 240, 20], ...
                'XLim', [minVal maxVal], 'YLim', [0 1], 'XTick', [], 'YTick', [], 'Box', 'on', 'HitTest', 'off');
            safeZone = patch(sliderAxes, [minVal, maxVal, maxVal, minVal], [0, 0, 1, 1], 'g', ...
                'FaceAlpha', 0.2, 'EdgeColor', 'none', 'HitTest', 'off');
            uistack(safeZone, 'bottom');
            slider = uicontrol('Parent', parent, 'Style', 'slider', 'Position', [xPos, yPos-20, 240, 20], ...
                'Min', minVal, 'Max', maxVal, 'Value', handles.defaultParams.(tag), ...
                'SliderStep', [step/(maxVal-minVal) 10*step/(maxVal-minVal)], 'Callback', @(s,e) updateParameter(tag, get(s,'Value')), ...
                'Tooltip', tooltipText);
            addlistener(slider, 'ContinuousValueChange', @(s,e) updateParameter(tag, get(s,'Value')));
            safeRangeText = uicontrol('Parent', parent, 'Style', 'text', 'Position', [xPos, yPos-35, 240, 15], ...
                  'String', 'Safe: ', 'FontSize', 8, 'BackgroundColor', [0.94 0.94 0.94], ...
                  'HorizontalAlignment', 'left', 'ForegroundColor', [0 0.5 0], 'Tooltip', 'Dynamically calculated safe operating range');
            
            handles.([tag '_slider']) = slider;
            handles.([tag '_safeZone']) = safeZone;
            handles.([tag '_safeRangeText']) = safeRangeText;
        end
    end

    function createResultsDisplay(parent)
        topMargin = 0.775; rowHeight = 0.19; rowGap = 0.055; margin = 0.07;
        colWidth = (1 - 4*margin)/3;
        yPositions = topMargin - (0:3)*(rowHeight + rowGap);
        
        handles.gridVoltageAxes = createAxes('Grid Voltages', 'Time (s)', 'Voltage (kV)', [margin, yPositions(1), colWidth, rowHeight], parent);
        handles.upperVoltageAxes = createAxes('MMC Upper Arm Voltages', 'Time (s)', 'Voltage (kV)', [2*margin + colWidth, yPositions(1), colWidth, rowHeight], parent);
        handles.lowerVoltageAxes = createAxes('MMC Lower Arm Voltages', 'Time (s)', 'Voltage (kV)', [3*margin + 2*colWidth, yPositions(1), colWidth, rowHeight], parent);
        handles.gridCurrentAxes = createAxes('Grid Currents', 'Time (s)', 'Current (kA)', [margin, yPositions(2), colWidth, rowHeight], parent);
        handles.upperCurrentAxes = createAxes('MMC Upper Arm Currents', 'Time (s)', 'Current (kA)', [2*margin + colWidth, yPositions(2), colWidth, rowHeight], parent);
        handles.lowerCurrentAxes = createAxes('MMC Lower Arm Currents', 'Time (s)', 'Current (kA)', [3*margin + 2*colWidth, yPositions(2), colWidth, rowHeight], parent);
        
        handles.gridPowerAxes = createAxes('Grid Instantaneous Power', 'Time (s)', 'Power (MW)', [margin, yPositions(3), colWidth, rowHeight], parent);
        handles.upperPowerAxes = createAxes('MMC Upper Arm Power', 'Time (s)', 'Power (MW)', [2*margin + colWidth, yPositions(3), colWidth, rowHeight], parent);
        handles.lowerPowerAxes = createAxes('MMC Lower Arm Power', 'Time (s)', 'Power (MW)', [3*margin + 2*colWidth, yPositions(3), colWidth, rowHeight], parent);
        
        handles.powerPlaneAxes = createAxes('Operational Power Plane', 'Active Power (MW)', 'Reactive Power (MVAr)', [margin, yPositions(4), colWidth, rowHeight], parent);
        grid(handles.powerPlaneAxes, 'on'); box(handles.powerPlaneAxes, 'on');
        
        ppPos = [margin, yPositions(4), colWidth, rowHeight];
        btnW = 0.055; btnH = 0.028;
        handles.popoutButton = uicontrol('Parent', parent, 'Style', 'pushbutton', 'Units', 'normalized', ...
              'Position', [ppPos(1)+ppPos(3)-btnW-0.005, ppPos(2)+0.005, btnW, btnH], ...
              'String', 'POP-OUT', 'Callback', @openOpPlaneWindow, ...
              'BackgroundColor', [0.75 0.85 1], 'FontWeight', 'bold', 'Tooltip', 'Open a larger, mirrored Operational Power Plane window');
        
        handles.upperCapVoltageAxes = createAxes('Upper Arm SM Cap Voltages', 'Time (s)', 'Voltage (kV)', [2*margin + colWidth, yPositions(4), colWidth, rowHeight], parent);
        handles.lowerCapVoltageAxes = createAxes('Lower Arm SM Cap Voltages', 'Time (s)', 'Voltage (kV)', [3*margin + 2*colWidth, yPositions(4), colWidth, rowHeight], parent);
        
        % Power plane plotting (main)
        axes(handles.powerPlaneAxes); hold on;
        handles.PQ_boundary_V_plot = plot(handles.powerPlaneAxes, [0], [0], 'm-', 'LineWidth', 1.8, 'DisplayName', 'Voltage-limited');
        handles.PQ_boundary_C_plot = plot(handles.powerPlaneAxes, [0], [0], 'r-', 'LineWidth', 1.8, 'DisplayName', 'Current-limited');
        handles.PQ_rated_circle = plot(handles.powerPlaneAxes, [0], [0], 'k--', 'LineWidth', 1.2, 'DisplayName', 'Rated S (fixed)');
        handles.dragPoint = plot(handles.powerPlaneAxes, 0, 0, 'ro', 'MarkerSize', 8, 'LineWidth', 2, 'ButtonDownFcn', @startDrag, 'DisplayName', 'Operating Point');
        handles.violationMarker = plot(handles.powerPlaneAxes, nan, nan, 'r*', 'MarkerSize', 10, 'LineWidth', 1.5, 'Visible', 'off', 'DisplayName', 'Violation');
        handles.powerPlaneAlert = text(handles.powerPlaneAxes, 0, 0, '', 'Color', 'r', 'FontSize', 12, 'FontWeight', 'bold', 'HorizontalAlignment', 'center', 'VerticalAlignment', 'top', 'Visible', 'off');
        handles.legViolationCurrent = plot(handles.powerPlaneAxes, NaN, NaN, 'x', 'Color', [0.85 0 0], 'LineWidth', 1.5, 'DisplayName', 'Breach: Current');
        handles.legViolationVoltage = plot(handles.powerPlaneAxes, NaN, NaN, 's', 'Color', [0.6 0 0.8], 'LineWidth', 1.5, 'DisplayName', 'Breach: Voltage');
        handles.legViolationBoth    = plot(handles.powerPlaneAxes, NaN, NaN, 'p', 'Color', [0.85 0 0], 'LineWidth', 1.5, 'DisplayName', 'Breach: Current & Voltage');
        legend(handles.powerPlaneAxes, 'Location', 'northeast', 'Box', 'on');
        hold(handles.powerPlaneAxes, 'off');
        
        guidata(fig, handles);
        
        function ax = createAxes(titleStr, xlabelStr, ylabelStr, position, parentPanel)
            ax = axes('Parent', parentPanel, 'Units', 'normalized', 'Position', position, 'FontSize', 9, 'NextPlot', 'replacechildren');
            title(ax, titleStr, 'FontWeight', 'bold', 'FontSize', 10);
            xlabel(ax, xlabelStr, 'FontWeight', 'bold');
            ylabel(ax, ylabelStr, 'FontWeight', 'bold');
            grid(ax, 'on'); box(ax, 'on');
        end
    end

    function updateAllSafeZones(handles)
        m = 1.0;  % modulation index (assumed)
        Vac_kV     = str2double(get(handles.acVoltage, 'String'));
        Vdc_kV     = str2double(get(handles.dcVoltage, 'String'));
        Prated_MVA = str2double(get(handles.powerRating, 'String'));
        N          = str2double(get(handles.numSMs, 'String'));
        P_MW       = str2double(get(handles.pActive, 'String'));
        Q_MVAr     = str2double(get(handles.pReactive, 'String'));
        Rfilt_Ohm  = str2double(get(handles.filterRes, 'String'));
        Lfilt_mH   = str2double(get(handles.filterInd, 'String'));

        epsVal = 1e-6;
        safeLimits = struct(); safeInfo = struct();
        
        function updatePatchAndText(tag, minSafe, maxSafe, reasonMin, reasonMax)
            sliderMin = get(handles.([tag '_slider']), 'Min');
            sliderMax = get(handles.([tag '_slider']), 'Max');
            finalMin = max(sliderMin, minSafe);
            finalMax = min(sliderMax, maxSafe);
            if finalMin > finalMax, finalMin = finalMax; end
            set(handles.([tag '_safeZone']), 'XData', [finalMin, finalMax, finalMax, finalMin]);
            set(handles.([tag '_safeRangeText']), 'String', sprintf('Safe: %.3g to %.3g', finalMin, finalMax));
            safeLimits.(tag) = [finalMin, finalMax];
            safeInfo.(tag) = struct('minReason', reasonMin, 'maxReason', reasonMax);
        end

        % AC/DC coupling constraint
        safeMaxAC = m * Vdc_kV * sqrt(3/8);
        updatePatchAndText('acVoltage', get(handles.acVoltage_slider, 'Min'), safeMaxAC, '', 'Limited by DC voltage & modulation (Vac ≤ m·Vdc·√(3/8))');

        safeMinDC = (Vac_kV * sqrt(8/3)) / max(m, epsVal);
        updatePatchAndText('dcVoltage', safeMinDC, get(handles.dcVoltage_slider, 'Max'), 'Must exceed Vac·√(8/3)/m', '');

        % Nameplate |S| must exceed operating |S|
        S_op = sqrt(P_MW^2 + Q_MVAr^2);
        updatePatchAndText('powerRating', S_op, get(handles.powerRating_slider, 'Max'), 'Must exceed operating |S|', '');

        % ---- Fixed-MVA circle for P and Q ----
        Scircle_MVA = Prated_MVA;  % fixed radius regardless of Vac
        safeMaxP_cb = sqrt(max(0, Scircle_MVA^2 - Q_MVAr^2));
        safeMaxQ_cb = sqrt(max(0, Scircle_MVA^2 - P_MW^2));
        updatePatchAndText('pActive',   -safeMaxP_cb, +safeMaxP_cb, 'Inside fixed |S| circle', 'Inside fixed |S| circle');
        updatePatchAndText('pReactive', -safeMaxQ_cb, +safeMaxQ_cb, 'Inside fixed |S| circle', 'Inside fixed |S| circle');

        % Grid current hint: fixed-MVA basis -> I_limit depends on Vac (kA)
        I_limit_kA = Prated_MVA / (sqrt(3) * max(Vac_kV, epsVal));  % thermal/current limit for fixed MVA
        % Voltage headroom across filter
        Vln_peak = Vac_kV*1e3/sqrt(3) * sqrt(2);
        Z_filter = sqrt(Rfilt_Ohm^2 + (2*pi*50 * Lfilt_mH*1e-3)^2);
        I_filter_max_peak = (m*Vdc_kV*1e3/2 - Vln_peak) / (Z_filter + epsVal);
        I_filter_max_kA = max(0, I_filter_max_peak / sqrt(2) / 1000);
        [safeMaxI, idxMin] = min([I_limit_kA, I_filter_max_kA]);
        limiterName = ternary(idxMin==1, 'Fixed-MVA current (|S|/√3·Vac)', 'Voltage headroom @ filter');
        maxCurrent = max(1.2 * safeMaxI, 5);
        set(handles.gridCurrent_slider, 'Max', maxCurrent);
        set(handles.gridCurrentSliderAxes, 'XLim', [0, maxCurrent]);
        set(handles.gridCurrentSafeZone, 'XData', [0, safeMaxI, safeMaxI, 0]);
        set(handles.gridCurrentSafeRange, 'String', sprintf('Safe range: 0 to %.3g kA (%s)', safeMaxI, limiterName));
        safeLimits.gridCurrent = [0, safeMaxI];
        safeInfo.gridCurrent = struct('minReason','>= 0', 'maxReason', limiterName);
        
        % Component hints (placeholders)
        safeMinN = Vdc_kV / 2.0;
        updatePatchAndText('numSMs', safeMinN, get(handles.numSMs_slider, 'Max'), '≥ Vdc/2 (kV per SM≈1)', '');

        safeMinC = abs(str2double(get(handles.pActive, 'String'))) * N * 1000 / (15 * pi * (Vdc_kV^2 + epsVal));
        updatePatchAndText('smCap', safeMinC, get(handles.smCap_slider, 'Max'), 'Ripple/energy balance', '');

        safeMinLarm = 0.01 * Vdc_kV; 
        S_op_abs = S_op;
        safeMaxLarm = 100 * Vdc_kV * Vac_kV / (100 * pi * sqrt(2) * (S_op_abs + epsVal));
        updatePatchAndText('armInd', safeMinLarm, safeMaxLarm, 'Min from Vdc', 'Max from power flow');
        
        I_for_filters = max(S_op_abs / (sqrt(3) * (Vac_kV + epsVal)), 1e-9);
        safeMaxRfilt = (0.01 * Prated_MVA) / (3 * (I_for_filters^2));
        updatePatchAndText('filterRes', get(handles.filterRes_slider, 'Min'), safeMaxRfilt, '', 'Loss limit ~1% S (I from P,Q)');

        safeMaxLfilt = 250 * Vac_kV / (100 * pi * sqrt(3) * (I_for_filters + epsVal));
        updatePatchAndText('filterInd', get(handles.filterInd_slider, 'Min'), safeMaxLfilt, '', 'Voltage drop / dynamics (I from P,Q)');
        
        handles.safeLimits = safeLimits;
        handles.safeLimitInfo = safeInfo;
        guidata(fig, handles);
    end

    function updateErrorIndicator()
        handles = guidata(fig);
        if ~isfield(handles, 'safeLimits'), return; end
        
        all_params = fieldnames(handles.defaultParams);
        is_error = false; msgs = {};

        for i = 1:length(all_params)
            tag = all_params{i};
            if ~isfield(handles.safeLimits, tag) || isempty(handles.safeLimits.(tag)), continue; end
            val = str2double(get(handles.(tag), 'String'));
            lims = handles.safeLimits.(tag);
            info = handles.safeLimitInfo.(tag);
            below = val < lims(1) - 1e-9;
            above = val > lims(2) + 1e-9;
            if below || above
                set(handles.(tag), 'BackgroundColor', [1 0.8 0.8]);
                side = ternary(below, 'below min', 'above max');
                reason = ternary(below, info.minReason, info.maxReason);
                msgs{end+1} = sprintf('%s %s (%s)', tag, side, reason);
                is_error = true;
            else
                set(handles.(tag), 'BackgroundColor', [1 1 1]);
            end
        end
        
        if isfield(handles.safeLimits,'gridCurrent')
            val = str2double(get(handles.gridCurrent, 'String'));
            lims = handles.safeLimits.gridCurrent;
            is_current_error = (val < lims(1) - 1e-9) || (val > lims(2) + 1e-9);
            if is_current_error
                set(handles.gridCurrent, 'BackgroundColor', [1 0.8 0.8]);
                set(handles.gridCurrentSafeRange, 'ForegroundColor', 'r');
                msgs{end+1} = sprintf('Grid Current beyond %s', handles.safeLimitInfo.gridCurrent.maxReason);
            else
                set(handles.gridCurrent, 'BackgroundColor', [1 1 1]);
                set(handles.gridCurrentSafeRange, 'ForegroundColor', [0 0.5 0]);
            end
            is_error = is_error || is_current_error;
        end
        
        if is_error
            set(handles.errorLight, 'BackgroundColor', [1 0 0], 'Tooltip', ['ERROR! ' strjoin(msgs, '; ')]);
        else
            set(handles.errorLight, 'BackgroundColor', [0.8 0.8 0.8], 'Tooltip', 'System operating normally');
        end
    end

    function updateParameter(tag, val)
        if handles.programmaticUpdate, return; end
        currentTime = now * 86400;
        handles = guidata(fig);
        slider = handles.([tag '_slider']);
        val = max(get(slider, 'Min'), min(val, get(slider, 'Max')));
        if any(strcmp(tag, {'filterRes', 'filterInd', 'smCap'}))
            val = round(val*1000)/1000;
        else
            val = round(val*10)/10;
        end
        set(handles.(tag), 'String', num2str(val));
        set(slider, 'Value', val);
        
        if any(strcmp(tag, {'acVoltage', 'dcVoltage', 'pActive', 'pReactive', 'powerRating'})) && ~handles.updatingGridCurrent
            updateGridCurrentFromPQ();
        end
        
        updateAllSafeZones(handles);
        
        if handles.realTimeUpdate && (currentTime - handles.lastUpdateTime > handles.updateInterval)
            handles.lastUpdateTime = currentTime;
            guidata(fig, handles);
            runAnalysis();
        end
        updateErrorIndicator();
    end

    % Make Grid Current adjustable by user (re-computes P/Q to match S from I)
    function updateGridCurrent(~, val)
        if handles.programmaticUpdate || handles.updatingReactivePower, return; end
        handles = guidata(fig);
        handles.updatingGridCurrent = true;
        
        val = max(get(handles.gridCurrent_slider, 'Min'), min(val, get(handles.gridCurrent_slider, 'Max')));
        val = round(val*1000)/1000;
        set(handles.gridCurrent, 'String', num2str(val));
        set(handles.gridCurrent_slider, 'Value', val);
        
        V_ll = str2double(get(handles.acVoltage, 'String'));
        S_req = sqrt(3) * V_ll * val; % MVA (because V in kV and I in kA -> MW)
        P_prev = str2double(get(handles.pActive, 'String'));
        pfSign = get(handles.pfSignToggle, 'UserData'); % +1 lag, -1 lead
        
        if S_req + 1e-12 >= abs(P_prev)
            Q_new = pfSign * sqrt(max(0, S_req^2 - P_prev^2));
            P_new = P_prev;
        else
            P_new = sign(P_prev) * S_req;
            Q_new = 0;
        end
        
        handles.programmaticUpdate = true;
        set(handles.pActive, 'String', sprintf('%.1f', P_new));
        set(handles.pActive_slider, 'Value', min(max(P_new, get(handles.pActive_slider,'Min')), get(handles.pActive_slider,'Max')));
        set(handles.pReactive, 'String', sprintf('%.1f', Q_new));
        set(handles.pReactive_slider, 'Value', min(max(Q_new, get(handles.pReactive_slider,'Min')), get(handles.pReactive_slider,'Max')));
        handles.programmaticUpdate = false;
        
        handles.lastUpdateTime = now * 86400;
        handles.updatingGridCurrent = false;
        guidata(fig, handles);
        updateAllSafeZones(handles);
        runAnalysis();
    end

    function updateGridCurrentFromPQ()
        handles = guidata(fig);
        if handles.updatingGridCurrent || handles.updatingReactivePower, return; end
        P = str2double(get(handles.pActive, 'String'));
        Q = str2double(get(handles.pReactive, 'String'));
        V_ll = str2double(get(handles.acVoltage, 'String'));
        S = sqrt(P^2 + Q^2);
        I_grid = S / (sqrt(3) * V_ll + 1e-6); % kA
        I_grid = min(max(I_grid, get(handles.gridCurrent_slider, 'Min')), get(handles.gridCurrent_slider, 'Max'));
        handles.programmaticUpdate = true;
        set(handles.gridCurrent, 'String', sprintf('%.3f',I_grid));
        set(handles.gridCurrent_slider, 'Value', I_grid);
        handles.programmaticUpdate = false;
        guidata(fig, handles);
        updateAllSafeZones(handles);
        updateErrorIndicator();
    end

    function togglePowerFactorSign(src, ~)
        if get(src, 'Value')
            set(src, 'String', 'LAGGING (Q+)', 'BackgroundColor', [0.2 0.6 1], 'UserData', 1);
        else
            set(src, 'String', 'LEADING (Q-)', 'BackgroundColor', [1 0.6 0.2], 'UserData', -1);
        end
        updateGridCurrentFromPQ();
        runAnalysis();
    end

    function resetParameters(~,~)
        handles = guidata(fig);
        handles.programmaticUpdate = true;
        fields = fieldnames(handles.defaultParams);
        for i = 1:length(fields)
            field = fields{i};
            set(handles.(field), 'String', num2str(handles.defaultParams.(field)));
            set(handles.([field '_slider']), 'Value', handles.defaultParams.(field));
        end
        set(handles.capacitorDriftToggle, 'Value', 0);
        set(handles.pfSignToggle, 'Value', 1, 'String', 'LAGGING (Q+)', 'BackgroundColor', [0.2 0.6 1], 'UserData', 1);
        set(handles.powerPlaneAlert, 'Visible', 'off');
        set(handles.powerPlaneAxes, 'XColor', 'k', 'YColor', 'k', 'LineWidth', 0.5);
        updateGridCurrentFromPQ();
        handles.programmaticUpdate = false;
        guidata(fig, handles);
        runAnalysis();
    end

    function exportResults(~,~)
        handles = guidata(fig);
        try
            [file, path] = uiputfile('MMC_Results.png', 'Save Results As');
            if isequal(file,0) || isequal(path,0), return; end
            exportgraphics(handles.resultsPanel, fullfile(path, file), 'Resolution', 300);
            msgbox(sprintf('Results panel saved to:\n%s', fullfile(path, file)), 'Export Successful', 'help');
        catch ME
            errordlg(sprintf('Export failed:\n%s', ME.message), 'Export Error');
        end
    end

    % ===================== Preview Window (with styling fix) =====================
    function openBoundaryPreview(~,~)
        handles = guidata(fig);
        if ~isfield(handles, 'lastResults') || isempty(handles.lastResults)
            errordlg('No results to preview yet. Run the analysis first.', 'Nothing to preview');
            return;
        end
        R = handles.lastResults;

        % Assemble boundary table (closed seam) with voltage/current numbers
        angle_deg = R.phi_deg(:);                 % deg
        S_MVA     = R.S_boundary(:) / 1e6;
        P_MW      = R.P_boundary_combined(:) / 1e6;
        Q_MVAr    = R.Q_boundary_combined(:) / 1e6;
        limiter   = string(R.kind_at(:));         % 'V' or 'C'
        limLabel  = repmat("Current", numel(limiter), 1);
        limLabel(limiter=='V') = "Voltage";

        Vreq_kV = R.Vreq_pk_close(:) / 1e3;       % kV (peak)
        Vlim_kV = (R.Vmax_pk) / 1e3;              % scalar
        Ireq_kA = R.Ireq_pk_close(:) / 1e3;       % kA (peak)
        Ilim_kA = (R.I_rated_pk) / 1e3;           % scalar
        Vutil_pct = 100 * (Vreq_kV ./ Vlim_kV);
        Iutil_pct = 100 * (Ireq_kA ./ Ilim_kA);

        T = table(angle_deg, S_MVA, P_MW, Q_MVAr, limLabel, ...
                  Vreq_kV, repmat(Vlim_kV,size(Vreq_kV)), Vutil_pct, ...
                  Ireq_kA, repmat(Ilim_kA,size(Ireq_kA)), Iutil_pct, ...
            'VariableNames', {'angle_deg','S_MVA','P_MW','Q_MVAr','limiter', ...
                              'V_req_pk_kV','V_lim_pk_kV','V_util_pct', ...
                              'I_req_pk_kA','I_lim_pk_kA','I_util_pct'});

        prevFig = uifigure('Name','Operational Boundary Preview', ...
                           'Position',[260 120 1100 650], 'Color','w');
        uilabel(prevFig, 'Text', ...
            'Preview of boundary data. Magenta = voltage-limited rows; Red = current-limited rows.', ...
            'Position',[20 615 840 22], 'FontWeight','bold');

        tbl = uitable(prevFig, 'Data', T, 'Position',[20 80 1060 520], 'RowStriping','on', 'FontSize', 12);
        tbl.ColumnWidth = {80, 90, 90, 90, 90, 110, 110, 90, 110, 110, 90};

        % Styling (use FontColor)
        idxV = find(R.kind_at(:) == 'V');
        idxC = find(R.kind_at(:) == 'C');
        colVutil = find(strcmp(T.Properties.VariableNames, 'V_util_pct'));
        colIutil = find(strcmp(T.Properties.VariableNames, 'I_util_pct'));
        colLim   = find(strcmp(T.Properties.VariableNames, 'limiter'));
        styleV = uistyle('FontWeight','bold','FontColor',[0.6 0 0.8]); % magenta
        styleC = uistyle('FontWeight','bold','FontColor',[0.85 0 0]);  % red
        applyStyle(tbl, styleV, idxV, [colVutil colLim]);
        applyStyle(tbl, styleC, idxC, [colIutil colLim]);

        % Buttons
        uibutton(prevFig, 'Text','Export to Excel...', 'FontWeight','bold', ...
            'Position',[20 25 180 34], 'ButtonPushedFcn', @(~,~) exportBoundaryExcel());
        uibutton(prevFig, 'Text','Close', 'Position',[210 25 100 34], ...
            'ButtonPushedFcn', @(src,~) close(prevFig));

        % helper for robust styling across releases
        function applyStyle(tblH, sty, rowIdx, colIdx)
            if isempty(rowIdx) || isempty(colIdx), return; end
            try
                addStyle(tblH, sty, 'row', rowIdx, 'column', colIdx);
            catch
                for r = rowIdx(:).'
                    for c = colIdx(:).'
                        addStyle(tblH, sty, 'cell', [r c]);
                    end
                end
            end
        end
    end
    % ===========================================================================

    function exportBoundaryExcel(~,~)
        handles = guidata(fig);
        if ~isfield(handles, 'lastResults') || isempty(handles.lastResults)
            errordlg('No results to export yet. Run the analysis first.', 'Nothing to export');
            return;
        end
        R = handles.lastResults;

        angle_deg = R.phi_deg(:);
        S_MVA     = R.S_boundary(:)/1e6;
        P_MW      = R.P_boundary_combined(:)/1e6;
        Q_MVAr    = R.Q_boundary_combined(:)/1e6;
        limiter   = string(R.kind_at(:));
        limiterLabel = repmat("Current", numel(limiter), 1);
        limiterLabel(limiter=='V') = "Voltage";

        Vreq_kV = R.Vreq_pk_close(:) / 1e3;
        Vlim_kV = (R.Vmax_pk) / 1e3;
        Ireq_kA = R.Ireq_pk_close(:) / 1e3;
        Ilim_kA = (R.I_rated_pk) / 1e3;
        Vutil_pct = 100 * (Vreq_kV ./ Vlim_kV);
        Iutil_pct = 100 * (Ireq_kA ./ Ilim_kA);

        T = table(angle_deg, S_MVA, P_MW, Q_MVAr, limiterLabel, ...
                  Vreq_kV, repmat(Vlim_kV,size(Vreq_kV)), Vutil_pct, ...
                  Ireq_kA, repmat(Ilim_kA,size(Ireq_kA)), Iutil_pct, ...
            'VariableNames', {'angle_deg','S_MVA','P_MW','Q_MVAr','limiter', ...
                              'V_req_pk_kV','V_lim_pk_kV','V_util_pct', ...
                              'I_req_pk_kA','I_lim_pk_kA','I_util_pct'});

        [file, path] = uiputfile('MMC_Operational_Boundary.xlsx', 'Save Boundary to Excel');
        if isequal(file,0) || isequal(path,0), return; end
        xlsxPath = fullfile(path, file);

        try
            writetable(T, xlsxPath, 'Sheet', 'Boundary', 'Range', 'A1');
            Tseg = table(R.P_boundary_V(:)/1e6, R.Q_boundary_V(:)/1e6, ...
                         R.P_boundary_C(:)/1e6, R.Q_boundary_C(:)/1e6, ...
                         'VariableNames', {'P_V_MW','Q_V_MVAr','P_C_MW','Q_C_MVAr'});
            writetable(Tseg, xlsxPath, 'Sheet', 'Segments', 'Range', 'A1');

            metaNames = {'Vac_kV','Vdc_kV','S_rated_MVA','Num_SM',...
                         'SM_Cap_mF','Arm_L_mH','Filter_R_Ohm','Filter_L_mH', ...
                         'Vmax_pk_kV','I_rated_pk_kA'};
            metaVals  = [str2double(get(handles.acVoltage,'String')), ...
                         str2double(get(handles.dcVoltage,'String')), ...
                         str2double(get(handles.powerRating,'String')), ...
                         str2double(get(handles.numSMs,'String')), ...
                         str2double(get(handles.smCap,'String')), ...
                         str2double(get(handles.armInd,'String')), ...
                         str2double(get(handles.filterRes,'String')), ...
                         str2double(get(handles.filterInd,'String')), ...
                         R.Vmax_pk/1e3, R.I_rated_pk/1e3];
            Tmeta = table(metaNames(:), metaVals(:), 'VariableNames', {'Name','Value'});
            writetable(Tmeta, xlsxPath, 'Sheet', 'Meta', 'Range', 'A1');

            % Fixed nameplate circle for chart
            PratedDisplay = handles.lastResults.Prated_MVA_display; % = nameplate MVA
            th_deg = (0:1:360).';
            rc_P = PratedDisplay * cosd(th_deg);
            rc_Q = PratedDisplay * sind(th_deg);
            Tcirc = table(rc_P(:), rc_Q(:), 'VariableNames', {'Rated_P_MW','Rated_Q_MVAr'});
            writetable(Tcirc, xlsxPath, 'Sheet', 'ChartData', 'Range', 'A1');
        catch ME
            errordlg(sprintf('Failed writing data to Excel:\n%s', ME.message), 'Excel Export Error');
            return;
        end

        % Try to embed a native Excel chart (Windows)
        didEmbedNativeChart = false;
        if ispc
            try
                e = actxserver('Excel.Application');
                e.DisplayAlerts = false;
                wb = e.Workbooks.Open(xlsxPath);

                wsB   = wb.Worksheets.Item('Boundary');
                wsSeg = wb.Worksheets.Item('Segments');
                wsCD  = wb.Worksheets.Item('ChartData');

                nSeg = height(Tseg) + 1;   
                nCD  = height(Tcirc) + 1;

                left = wsB.Range('J2').Left;
                top  = wsB.Range('J2').Top;
                width = 720; height = 420;
                chObj = wsB.ChartObjects.Add(left, top, width, height);
                ch = chObj.Chart;
                ch.ChartType = 75; % xlXYScatterLinesNoMarkers

                rgb = @(r,g,b) (r + 256*g + 65536*b);

                serV = ch.SeriesCollection.NewSeries;
                serV.Name    = 'Operational Boundary — Voltage-limited';
                serV.XValues = wsSeg.Range(sprintf('A2:A%d', nSeg));
                serV.Values  = wsSeg.Range(sprintf('B2:B%d', nSeg));
                serV.Format.Line.ForeColor.RGB = rgb(255,0,255);
                serV.Format.Line.Weight = 1.75;

                serC = ch.SeriesCollection.NewSeries;
                serC.Name    = 'Operational Boundary — Current-limited';
                serC.XValues = wsSeg.Range(sprintf('C2:C%d', nSeg));
                serC.Values  = wsSeg.Range(sprintf('D2:D%d', nSeg));
                serC.Format.Line.ForeColor.RGB = rgb(255,0,0);
                serC.Format.Line.Weight = 1.75;

                serR = ch.SeriesCollection.NewSeries;
                serR.Name    = 'Rated S (fixed)';
                serR.XValues = wsCD.Range(sprintf('A2:A%d', nCD));
                serR.Values  = wsCD.Range(sprintf('B2:B%d', nCD));
                serR.Format.Line.ForeColor.RGB = rgb(0,0,0);
                serR.Format.Line.Weight = 1.25;

                ch.HasTitle = true;
                ch.ChartTitle.Text = 'Operational Power Plane';
                axX = ch.Axes(1); axY = ch.Axes(2);
                axX.HasTitle = true; axX.AxisTitle.Characters.Text = 'Active Power (MW)';
                axY.HasTitle = true; axY.AxisTitle.Characters.Text = 'Reactive Power (MVAr)';
                ch.HasLegend = true;

                wb.Save();
                wb.Close(false);
                e.Quit();
                delete(e);

                didEmbedNativeChart = true;
                msgbox(sprintf('Boundary data and embedded chart saved to:\n%s', xlsxPath), 'Export Successful', 'help');
            catch ME
                try, wb.Close(false); catch, end
                try, e.Quit(); delete(e); catch, end
                warning('Native Excel chart embedding failed: %s', ME.message);
            end
        end

        if ~didEmbedNativeChart
            pngTemp = fullfile(tempdir, ['MMC_Boundary_' char(java.util.UUID.randomUUID) '.png']);
            try
                makeBoundaryPng(R, pngTemp);
                didEmbedPng = false;
                if ispc
                    try
                        e = actxserver('Excel.Application'); e.DisplayAlerts = false;
                        wb = e.Workbooks.Open(xlsxPath);
                        ws = wb.Worksheets.Item('Boundary');
                        anchorLeft = ws.Range('J2').Left; anchorTop  = ws.Range('J2').Top;
                        ws.Shapes.AddPicture(pngTemp, 0, 1, anchorLeft, anchorTop, 720, 420);
                        wb.Save(); wb.Close(false); e.Quit(); delete(e);
                        didEmbedPng = true;
                        msgbox(sprintf(['Boundary data exported to:\n%s\nEmbedded image inserted into sheet (PNG).'], xlsxPath), 'Export Successful', 'help');
                    catch
                        try, wb.Close(false); catch, end
                        try, e.Quit(); delete(e); catch, end
                    end
                end
                if ~didEmbedPng
                    [pth, name] = fileparts(xlsxPath);
                    pngCopy = fullfile(pth, [name '_Boundary.png']);
                    copyfile(pngTemp, pngCopy);
                    msgbox(sprintf(['Boundary data exported to:\n%s\n\nPNG was saved alongside the workbook:\n%s'], xlsxPath, pngCopy), 'Export Completed (PNG saved)', 'warn');
                end
                if exist(pngTemp,'file'), delete(pngTemp); end
            catch ME
                warning('Failed to create/attach boundary image: %s', ME.message);
                msgbox(sprintf('Boundary data exported to:\n%s\n\nImage/Chart embedding failed.', xlsxPath), 'Export Completed (no chart)', 'warn');
            end
        end
    end

    function makeBoundaryPng(R, pngPath)
        f = figure('Visible','off','Color','w','Position',[100 100 900 600]);
        ax = axes('Parent',f); hold(ax,'on'); grid(ax,'on'); box(ax,'on');
        Prated = R.Prated_MVA_display;  % fixed MVA
        th = linspace(0,2*pi,400);
        plot(ax, Prated*cos(th), Prated*sin(th), 'k--', 'LineWidth',1.2, 'DisplayName','Rated S (fixed)');
        plot(ax, R.P_boundary_V/1e6, R.Q_boundary_V/1e6, 'm-', 'LineWidth',1.8, 'DisplayName','Operational Boundary — Voltage-limited');
        plot(ax, R.P_boundary_C/1e6, R.Q_boundary_C/1e6, 'r-', 'LineWidth',1.8, 'DisplayName','Operational Boundary — Current-limited');
        xlabel(ax,'Active Power (MW)','FontWeight','bold');
        ylabel(ax,'Reactive Power (MVAr)','FontWeight','bold');
        title(ax,'Operational Power Plane','FontWeight','bold');
        maxV = max([Prated*1.1, ...
                    max(abs(R.P_boundary_V/1e6),[],'omitnan'), ...
                    max(abs(R.Q_boundary_V/1e6),[],'omitnan'), ...
                    max(abs(R.P_boundary_C/1e6),[],'omitnan'), ...
                    max(abs(R.Q_boundary_C/1e6),[],'omitnan'), 1]);
        xlim(ax,[-maxV maxV]); ylim(ax,[-maxV maxV]);
        legend(ax,'Location','northeast','Box','on');
        exportgraphics(f, pngPath, 'Resolution', 220);
        close(f);
    end
    
    function saveConfig(~,~)
        cfg = getCurrentConfig();
        try
            [file, path] = uiputfile('MMC_Config.mat', 'Save Configuration As');
            if isequal(file,0) || isequal(path,0), return; end
            save(fullfile(path,file), '-struct', 'cfg');
            msgbox('Configuration saved.','Saved','help');
        catch ME
            errordlg(sprintf('Save failed:\n%s', ME.message), 'Save Error');
        end
    end

    function loadConfig(~,~)
        try
            [file, path] = uigetfile({'*.mat','MAT-files (*.mat)'}, 'Load Configuration');
            if isequal(file,0) || isequal(path,0), return; end
            S = load(fullfile(path,file));
            applyConfig(S);
            updateAllSafeZones(handles);
            runAnalysis();
            msgbox('Configuration loaded.','Loaded','help');
        catch ME
            errordlg(sprintf('Load failed:\n%s', ME.message), 'Load Error');
        end
    end

    function cfg = getCurrentConfig()
        params = struct();
        fields = fieldnames(handles.defaultParams);
        for i = 1:length(fields)
            params.(fields{i}) = str2double(get(handles.(fields{i}),'String'));
        end
        cfg.version = 12; % fixed-MVA basis version
        cfg.params = params;
        cfg.showCapDrift = get(handles.capacitorDriftToggle, 'Value');
        cfg.pfSign = get(handles.pfSignToggle, 'UserData');
        cfg.timestamp = datestr(now);
    end

    function applyConfig(S)
        handles = guidata(fig);
        if ~isfield(S,'params'), error('Invalid configuration file.'); end
        handles.programmaticUpdate = true;
        f = fieldnames(handles.defaultParams);
        for i = 1:length(f)
            k = f{i};
            if isfield(S.params,k)
                v = S.params.(k);
                if any(strcmp(k, {'filterRes','filterInd','smCap'}))
                    v = round(v*1000)/1000;
                else
                    v = round(v*10)/10;
                end
                set(handles.(k), 'String', num2str(v));
                set(handles.([k '_slider']), 'Value', v);
            end
        end
        if isfield(S,'showCapDrift')
            set(handles.capacitorDriftToggle,'Value',logical(S.showCapDrift));
        end
        if isfield(S,'pfSign') && (S.pfSign==1 || S.pfSign==-1)
            if S.pfSign>0
                set(handles.pfSignToggle,'Value',1,'String','LAGGING (Q+)', 'BackgroundColor',[0.2 0.6 1], 'UserData',1);
            else
                set(handles.pfSignToggle,'Value',0,'String','LEADING (Q-)', 'BackgroundColor',[1 0.6 0.2], 'UserData',-1);
            end
        end
        handles.programmaticUpdate = false;
        guidata(fig, handles);
        updateGridCurrentFromPQ();
    end

    function openOpPlaneWindow(~,~)
        handles = guidata(fig);
        if ~isempty(handles.opPlaneFig) && isvalid(handles.opPlaneFig)
            figure(handles.opPlaneFig); return;
        end
        handles.opPlaneFig = figure('Name','Operational Power Plane (Pop-out)', ...
                                    'NumberTitle','off', ...
                                    'Position',[300, 150, 900, 700], ...
                                    'Color',[1 1 1], ...
                                    'CloseRequestFcn',@closeOpPlaneFig);
        handles.opPlaneAxesLarge = axes('Parent', handles.opPlaneFig, 'Units','normalized', ...
                                        'Position',[0.09 0.1 0.86 0.82], 'FontSize', 11); 
        title(handles.opPlaneAxesLarge, 'Operational Power Plane', 'FontWeight','bold');
        xlabel(handles.opPlaneAxesLarge, 'Active Power (MW)', 'FontWeight','bold');
        ylabel(handles.opPlaneAxesLarge, 'Reactive Power (MVAr)', 'FontWeight','bold');
        grid(handles.opPlaneAxesLarge, 'on'); box(handles.opPlaneAxesLarge, 'on');
        hold(handles.opPlaneAxesLarge, 'on');
        handles.PQ_boundary_V_plot_large = plot(handles.opPlaneAxesLarge, [0], [0], 'm-', 'LineWidth', 1.8, 'DisplayName', 'Operational Boundary — Voltage-limited');
        handles.PQ_boundary_C_plot_large = plot(handles.opPlaneAxesLarge, [0], [0], 'r-', 'LineWidth', 1.8, 'DisplayName', 'Operational Boundary — Current-limited');
        handles.PQ_rated_circle_large = plot(handles.opPlaneAxesLarge, [0], [0], 'k--', 'LineWidth', 1.2, 'DisplayName', 'Rated S (fixed)');
        handles.dragPoint_large = plot(handles.opPlaneAxesLarge, 0, 0, 'ro', 'MarkerSize', 9, 'LineWidth', 2, 'DisplayName','Operating Point', 'ButtonDownFcn', @startDrag);
        handles.violationMarker_large = plot(handles.opPlaneAxesLarge, nan, nan, 'r*', 'MarkerSize', 12, 'LineWidth', 1.6, 'Visible','off', 'DisplayName','Violation');
        handles.powerPlaneAlert_large = text(handles.opPlaneAxesLarge, 0, 0, '', 'Color', 'r', 'FontSize', 13, 'FontWeight', 'bold', 'HorizontalAlignment', 'center', 'VerticalAlignment', 'top', 'Visible','off');
        handles.legViolationCurrent_large = plot(handles.opPlaneAxesLarge, NaN, NaN, 'x', 'Color', [0.85 0 0], 'LineWidth', 1.6, 'DisplayName', 'Breach: Current');
        handles.legViolationVoltage_large = plot(handles.opPlaneAxesLarge, NaN, NaN, 's', 'Color', [0.6 0 0.8], 'LineWidth', 1.6, 'DisplayName', 'Breach: Voltage');
        handles.legViolationBoth_large    = plot(handles.opPlaneAxesLarge, NaN, NaN, 'p', 'Color', [0.85 0 0], 'LineWidth', 1.6, 'DisplayName', 'Breach: Current & Voltage');
        legend(handles.opPlaneAxesLarge, 'Location','northeast', 'Box','on');
        hold(handles.opPlaneAxesLarge, 'off');
        guidata(fig, handles);
        runAnalysis();
    end

    function closeOpPlaneFig(src, ~)
        handles = guidata(fig);
        try, delete(src); catch, end
        handles.opPlaneFig = [];
        handles.opPlaneAxesLarge = [];
        handles.PQ_boundary_V_plot_large = [];
        handles.PQ_boundary_C_plot_large = [];
        handles.PQ_rated_circle_large = [];
        handles.dragPoint_large = [];
        handles.violationMarker_large = [];
        handles.powerPlaneAlert_large = [];
        handles.legViolationCurrent_large = [];
        handles.legViolationVoltage_large = [];
        handles.legViolationBoth_large = [];
        guidata(fig, handles);
    end

    function runAnalysis(varargin)
        if ~isvalid(fig), return; end
        handles = guidata(fig);
        params = struct();
        fields = fieldnames(handles.defaultParams);
        for i = 1:length(fields)
            params.(fields{i}) = str2double(get(handles.(fields{i}),'String'));
        end
        params.showCapDrift = get(handles.capacitorDriftToggle, 'Value');
        
        results = analyzeMMC_fixedMVA(params.acVoltage, params.vacNominal, params.dcVoltage, params.powerRating, ...
                           params.numSMs, params.smCap, params.armInd, ...
                           params.filterRes, params.filterInd, ...
                           params.pActive, params.pReactive, ...
                           params.showCapDrift);
        
        results.params = params;
        handles.lastResults = results;
        guidata(fig, handles);
        
        updatePlots(results);
        updateErrorIndicator();
        drawnow limitrate nocallbacks;
    end

    function updatePlots(results)
        handles = guidata(fig);
        updateWaveformPlot(handles.gridVoltageAxes, results.time, results.gridVoltages, 1e3, 'kV');
        updateWaveformPlot(handles.upperVoltageAxes, results.time, results.upperArmVoltages, 1e3, 'kV');
        updateWaveformPlot(handles.lowerVoltageAxes, results.time, results.lowerArmVoltages, 1e3, 'kV');
        updateWaveformPlot(handles.gridCurrentAxes, results.time, results.gridCurrents, 1e3, 'kA');
        updateWaveformPlot(handles.upperCurrentAxes, results.time, results.upperArmCurrents, 1e3, 'kA');
        updateWaveformPlot(handles.lowerCurrentAxes, results.time, results.lowerArmCurrents, 1e3, 'kA');
        updateWaveformPlot(handles.upperCapVoltageAxes, results.time_cap, results.smVoltageUpper, 1e3, 'kV');
        updateWaveformPlot(handles.lowerCapVoltageAxes, results.time_cap, results.smVoltageLower, 1e3, 'kV');
        updateWaveformPlot(handles.upperPowerAxes, results.time, results.upperArmPower, 1e6, 'MW');
        updateWaveformPlot(handles.lowerPowerAxes, results.time, results.lowerArmPower, 1e6, 'MW');
        updateWaveformPlot(handles.gridPowerAxes, results.time, results.phaseActivePower, 1e6, 'MW');

        % Power plane
        ax = handles.powerPlaneAxes;
        PratedDisp = results.Prated_MVA_display;      % fixed nameplate MVA
        theta_circ = linspace(0, 2*pi, 200);
        set(handles.PQ_rated_circle, 'XData', PratedDisp * cos(theta_circ), 'YData', PratedDisp * sin(theta_circ));
        set(handles.PQ_boundary_V_plot, 'XData', results.P_boundary_V/1e6, 'YData', results.Q_boundary_V/1e6);
        set(handles.PQ_boundary_C_plot, 'XData', results.P_boundary_C/1e6, 'YData', results.Q_boundary_C/1e6);
        
        opP = results.PQ_operating(1)/1e6;  opQ = results.PQ_operating(2)/1e6;
        set(handles.dragPoint, 'XData', opP, 'YData', opQ);
        
        maxV = max([PratedDisp*1.1, ...
                    max(abs(results.P_boundary_V/1e6),[],'omitnan'), ...
                    max(abs(results.Q_boundary_V/1e6),[],'omitnan'), ...
                    max(abs(results.P_boundary_C/1e6),[],'omitnan'), ...
                    max(abs(results.Q_boundary_C/1e6),[],'omitnan'), 1]);
        set(ax, 'XLim', [-maxV, maxV], 'YLim', [-maxV, maxV], 'PlotBoxAspectRatioMode','auto');
        stylePowerPlaneAxes(ax, handles.violationMarker, handles.powerPlaneAlert, results, maxV);
        
        if ~isempty(handles.opPlaneFig) && isvalid(handles.opPlaneFig) && ~isempty(handles.opPlaneAxesLarge) && isvalid(handles.opPlaneAxesLarge)
            axL = handles.opPlaneAxesLarge;
            set(handles.PQ_rated_circle_large, 'XData', PratedDisp * cos(theta_circ), 'YData', PratedDisp * sin(theta_circ));
            set(handles.PQ_boundary_V_plot_large, 'XData', results.P_boundary_V/1e6, 'YData', results.Q_boundary_V/1e6);
            set(handles.PQ_boundary_C_plot_large, 'XData', results.P_boundary_C/1e6, 'YData', results.Q_boundary_C/1e6);
            set(handles.dragPoint_large, 'XData', opP, 'YData', opQ);
            set(axL, 'XLim', [-maxV, maxV], 'YLim', [-maxV, maxV], 'PlotBoxAspectRatioMode','auto');
            stylePowerPlaneAxes(axL, handles.violationMarker_large, handles.powerPlaneAlert_large, results, maxV);
        end
        
        axesToLink = [handles.gridVoltageAxes, handles.upperVoltageAxes, handles.lowerVoltageAxes, ...
                      handles.gridCurrentAxes, handles.upperCurrentAxes, handles.lowerCurrentAxes, ...
                      handles.gridPowerAxes, handles.upperPowerAxes, handles.lowerPowerAxes];
        linkaxes(axesToLink, 'x');
        xlim(handles.gridVoltageAxes, [0, results.time(end)]);
        xlim(handles.upperCapVoltageAxes, [0, results.time_cap(end)]);
        xlim(handles.lowerCapVoltageAxes, [0, results.time_cap(end)]);
        
        guidata(fig, handles);
        
        function stylePowerPlaneAxes(axx, violMarker, alertTextObj, resultsStruct, maxValLocal)
            set(violMarker, 'Visible', 'off');
            set(alertTextObj, 'Visible', 'off');
            set(axx, 'XColor', 'k', 'YColor', 'k', 'LineWidth', 0.5);
            opP2 = resultsStruct.PQ_operating(1)/1e6;
            opQ2 = resultsStruct.PQ_operating(2)/1e6;
            if resultsStruct.breach.current && resultsStruct.breach.voltage
                set(violMarker, 'XData', opP2, 'YData', opQ2, 'Marker', 'p', 'Color', [0.85 0 0], 'Visible','on');
                set(alertTextObj, 'Position', [0, maxValLocal*0.92, 0], 'String', 'BREACH: Current & Voltage limits', 'Visible', 'on');
                set(axx, 'XColor', [0.85 0 0], 'YColor', [0.85 0 0], 'LineWidth', 2);
            elseif resultsStruct.breach.current
                set(violMarker, 'XData', opP2, 'YData', opQ2, 'Marker', 'x', 'Color', [0.85 0 0], 'Visible','on');
                set(alertTextObj, 'Position', [0, maxValLocal*0.92, 0], 'String', 'BREACH: Current limit', 'Visible', 'on');
                set(axx, 'XColor', [0.85 0 0], 'YColor', [0.85 0 0], 'LineWidth', 2);
            elseif resultsStruct.breach.voltage
                set(violMarker, 'XData', opP2, 'YData', opQ2, 'Marker', 's', 'Color', [0.6 0 0.8], 'Visible','on');
                set(alertTextObj, 'Position', [0, maxValLocal*0.92, 0], 'String', 'BREACH: Voltage headroom', 'Visible', 'on');
                set(axx, 'XColor', [0.6 0 0.8], 'YColor', [0.6 0 0.8], 'LineWidth', 2);
            end
        end
        
        function updateWaveformPlot(axx, t, data, scale, unitStr)
            cla(axx); hold(axx, 'on');
            skip = max(1, floor(length(t)/1000));
            plot(axx, t(1:skip:end), data(:, 1:skip:end)'/scale, 'LineWidth', 1.2);
            x_lim = xlim(axx); y_lim = ylim(axx);
            phaseColors = lines(3);
            text_height = 0.08 * (y_lim(2) - y_lim(1)); 
            start_y = y_lim(2) - 0.05 * (y_lim(2) - y_lim(1)); 
            for phase = 1:size(data,1)
                minVal = min(data(phase,:)/scale);
                maxVal = max(data(phase,:)/scale);
                yPos = start_y - (phase-1)*text_height;
                text_str = sprintf('Ph%d: %.2f/%.2f %s', phase, minVal, maxVal, unitStr);
                text(axx, x_lim(2)*0.98, yPos, text_str, ...
                    'Color', phaseColors(phase,:), 'FontSize', 8, ...
                    'HorizontalAlignment', 'right', 'VerticalAlignment', 'middle', ...
                    'BackgroundColor', [1 1 1 0.7], 'Margin', 1);
            end
            hold(axx, 'off');
        end
    end

    % ===== Dragging on power plane =====
    function startDrag(src,~)
        handles = guidata(fig);
        handles.dragActive = true;
        try
            ax = ancestor(src,'axes');
            if isfield(handles,'opPlaneAxesLarge') && ~isempty(handles.opPlaneAxesLarge) && isvalid(handles.opPlaneAxesLarge) ...
                    && isequal(ax, handles.opPlaneAxesLarge)
                handles.dragSource = 'large';
            else
                handles.dragSource = 'main';
            end
        catch
            handles.dragSource = 'main';
        end
        guidata(fig, handles);
    end

    function draggingFcn(~,~)
        handles = guidata(fig);
        if handles.realTimeUpdate && handles.dragActive
            currentTime = now * 86400;
            if currentTime - handles.lastDragTime < handles.updateInterval, return; end
            ax = handles.powerPlaneAxes;
            if isfield(handles,'dragSource') && strcmp(handles.dragSource,'large') ...
                    && ~isempty(handles.opPlaneAxesLarge) && isvalid(handles.opPlaneAxesLarge)
                ax = handles.opPlaneAxesLarge;
            end
            cp = get(ax, 'CurrentPoint');
            P = cp(1,1); Q = cp(1,2);
            handles.programmaticUpdate = true;
            set(handles.pActive, 'String', num2str(P,'%.1f'));
            set(handles.pActive_slider, 'Value', P);
            set(handles.pReactive, 'String', num2str(Q,'%.1f'));
            set(handles.pReactive_slider, 'Value', Q);
            handles.programmaticUpdate = false;
            updateGridCurrentFromPQ();
            handles.lastDragTime = currentTime;
            guidata(fig, handles);
            runAnalysis();
        end
    end

    function stopDrag(~,~)
        handles = guidata(fig);
        if handles.dragActive
            handles.dragActive = false;
            guidata(fig, handles);
            runAnalysis();
        end
    end
end

% ====================== ANALYSIS (Fixed-MVA basis) ======================
function results = analyzeMMC_fixedMVA(Vac_kV, ~, Vdc_kV, Prated_MVA, N, Csm_mF, Larm_mH, Rfilt_Ohm, Lfilt_mH, P_MW, Q_MVAr, showCapDrift)
    eps0 = 1e-12;
    Vac = Vac_kV * 1e3;            % V_LL,rms [V]
    Vdc = Vdc_kV * 1e3;            % DC link [V]
    Prated = Prated_MVA * 1e6;     % |S| nameplate [VA] (FIXED)
    P = P_MW * 1e6; Q = Q_MVAr * 1e6;   % W, var
    Csm = Csm_mF * 1e-3;           % F (per SM)
    Larm = Larm_mH * 1e-3;         % H
    Lfilt = Lfilt_mH * 1e-3;       % H
    f = 50;  w = 2*pi*f;
    Vln_rms  = max(Vac/sqrt(3), eps0);
    Vln_peak = sqrt(2)*Vln_rms;
    m = 1;                       % ideal modulation

    % ---- Current limit chosen to enforce a fixed |S| circle at actual Vac ----
    I_limit_rms = Prated / (sqrt(3) * max(Vac,eps0)); % A RMS per phase
    I_rated_pk  = sqrt(2) * I_limit_rms;             % A peak

    % ===== Time-domain waveforms at operating point =====
    if showCapDrift, t_total = 1; else, t_total = 0.1; end
    Ts = 1/(f*500);
    t = 0:Ts:t_total; numSteps = length(t);
    theta = w*t; phase_shifts = [0; -2*pi/3; 2*pi/3];

    S_op = sqrt(P^2 + Q^2);
    I_req = S_op/(3*Vln_rms + eps0);
    I_peak = sqrt(2) * I_req;
    phi_op = atan2(Q, P);
    gridVoltages = Vln_peak * sin(theta + phase_shifts);
    gridCurrents = I_peak    * sin(theta - phi_op + phase_shifts);
    gridCurrents_deriv = I_peak * w * cos(theta - phi_op + phase_shifts);

    v_converter = gridVoltages + Rfilt_Ohm * gridCurrents + Lfilt * gridCurrents_deriv;

    Idc_arm = P / (3 * max(Vdc,eps0));
    circ_current_total = Idc_arm;
    upperArmCurrents = 0.5 * gridCurrents + circ_current_total;
    lowerArmCurrents = -0.5 * gridCurrents + circ_current_total;
    di_upper_dt = 0.5 * gridCurrents_deriv;
    di_lower_dt = -0.5 * gridCurrents_deriv;
    upperArmVoltages = Vdc/2 - v_converter - Larm * di_upper_dt;
    lowerArmVoltages = Vdc/2 + v_converter - Larm * di_lower_dt;

    % ===== Capability boundary: radial sweep of |S| for each angle (uncapped) =====
    Nphi = 720;
    theta_deg = linspace(0,360, Nphi+1); theta_deg(end) = [];
    phi_range = deg2rad(theta_deg);

    Larm_eff = Larm/2;
    Zs = (Rfilt_Ohm) + 1j*w*(Lfilt + Larm_eff);
    Vd_pcc_peak = Vln_peak;
    Vmax_pk = m * (Vdc/2);

    function [Id_pk, Iq_pk] = IdIq_from_Sphi(Sabs, phi)
        Ploc = Sabs.*cos(phi);  Qloc = Sabs.*sin(phi);
        Id_pk = Ploc ./ (1.5*Vd_pcc_peak + eps0);
        Iq_pk = -Qloc ./ (1.5*Vd_pcc_peak + eps0);
    end
    function Vinv_pk = req_vpk(Sabs,phi)
        [Id_pk, Iq_pk] = IdIq_from_Sphi(Sabs, phi);
        Vinv_pk = abs(Vd_pcc_peak + Zs .* (Id_pk + 1j*Iq_pk));
    end
    function [viol, kind] = violates_any(Sabs, phi)
        Vinv_pk = req_vpk(Sabs, phi);
        if Vinv_pk > (Vmax_pk + 1e-9)
            viol = true; kind = 'V'; return;
        end
        [Id_pk, Iq_pk] = IdIq_from_Sphi(Sabs, phi);
        Ipk_try = abs(Id_pk + 1j*Iq_pk);
        if Ipk_try > (I_rated_pk + 1e-9)
            viol = true; kind = 'C'; return;
        end
        viol = false; kind = '';
    end

    S_star = zeros(size(phi_range));
    kind_at = repmat('C', size(phi_range));
    dS0 = max(Prated, 1) / 3000;   % seed step based on nameplate (not a cap)

    for k = 1:numel(phi_range)
        phi = phi_range(k);
        [viol0, kind0] = violates_any(0, phi);
        if viol0
            S_star(k) = 0; kind_at(k) = ternary(kind0=='','V',kind0); continue;
        end
        S_prev = 0; dS = dS0; iter_local = 0;
        while true
            iter_local = iter_local + 1;
            S_try = S_prev + dS;
            [viol, kind] = violates_any(S_try, phi);
            if viol
                % Optional: bisection refinement to approach the limit closely
                S_lo = S_prev; S_hi = S_try;
                for it = 1:20
                    S_mid = 0.5*(S_lo+S_hi);
                    [violMid, ~] = violates_any(S_mid, phi);
                    if violMid, S_hi = S_mid; else, S_lo = S_mid; end
                end
                S_star(k) = S_lo; kind_at(k) = kind;
                break;
            end
            if mod(iter_local, 2000) == 0, dS = dS * 2; end
            S_prev = S_try;
        end
    end

    P_boundary = S_star .* cos(phi_range);
    Q_boundary = S_star .* sin(phi_range);
    P_boundary = [P_boundary, P_boundary(1)];
    Q_boundary = [Q_boundary, Q_boundary(1)];
    kind_close = [kind_at, kind_at(1)];
    phi_close  = [phi_range, phi_range(1)];
    S_close    = [S_star, S_star(1)];

    P_V = P_boundary; Q_V = Q_boundary;
    P_C = P_boundary; Q_C = Q_boundary;
    maskV = (kind_close=='V'); maskC = (kind_close=='C');
    P_V(~maskV) = NaN; Q_V(~maskV) = NaN;
    P_C(~maskC) = NaN; Q_C(~maskC) = NaN;

    % Numbers at boundary (closed seam)
    [Id_b_pk, Iq_b_pk] = IdIq_from_Sphi(S_close, phi_close);
    Ireq_pk_close = abs(Id_b_pk + 1j*Iq_b_pk);
    Vreq_pk_close = abs(Vd_pcc_peak + Zs .* (Id_b_pk + 1j*Iq_b_pk));

    % Package boundary results
    results.P_boundary_V = P_V;
    results.Q_boundary_V = Q_V;
    results.P_boundary_C = P_C;
    results.Q_boundary_C = Q_C;
    results.P_boundary_combined = P_boundary;
    results.Q_boundary_combined = Q_boundary;
    results.S_boundary = S_close;
    results.phi_deg = rad2deg(phi_close);
    results.kind_at = kind_close;
    results.Vreq_pk_close = Vreq_pk_close;      % V (peak)
    results.Ireq_pk_close = Ireq_pk_close;      % A (peak)
    results.Vmax_pk = Vmax_pk;                  % V (peak) scalar
    results.I_rated_pk = I_rated_pk;            % A (peak) scalar

    % Operating point breach tagging
    results.PQ_operating = [P, Q];
    S_now = sqrt(P^2 + Q^2);
    phi_now = atan2(Q,P);
    [violNow, kindNow] = violates_any(S_now, phi_now);
    results.breach = struct('voltage', false, 'current', false);
    if violNow
        if kindNow=='V', results.breach.voltage = true; end
        if kindNow=='C', results.breach.current = true; end
    else
        [violUp, kindUp] = violates_any(S_now*(1+1e-6), phi_now);
        if violUp
            if kindUp=='V', results.breach.voltage = true; end
            if kindUp=='C', results.breach.current = true; end
        end
    end

    % Waveforms & capacitor voltages
    results.gridVoltages      = gridVoltages;
    results.gridCurrents      = gridCurrents;
    results.upperArmVoltages  = upperArmVoltages;
    results.lowerArmVoltages  = lowerArmVoltages;
    results.upperArmCurrents  = upperArmCurrents;
    results.lowerArmCurrents  = lowerArmCurrents;
    results.phaseActivePower  = v_converter .* gridCurrents;
    results.upperArmPower     = upperArmVoltages .* upperArmCurrents;
    results.lowerArmPower     = lowerArmVoltages .* lowerArmCurrents;

    Vc_nom = max(Vdc / (2*max(N,1)), eps0);
    v_c_upper = Vc_nom * ones(3, numSteps);
    v_c_lower = Vc_nom * ones(3, numSteps);
    drift_power_offset = 0;
    if showCapDrift, drift_power_offset = 0.002 * Prated / 6; end
    for phase = 1:3
        E_upper = 0.5 * Csm * Vc_nom^2 * N; E_lower = E_upper;
        for i = 2:numSteps
            P_upper = upperArmVoltages(phase, i-1) .* upperArmCurrents(phase, i-1);
            P_lower = lowerArmVoltages(phase, i-1) .* lowerArmCurrents(phase, i-1);
            E_upper = E_upper + (P_upper + drift_power_offset) * Ts;
            E_lower = E_lower + (P_lower + drift_power_offset) * Ts;
            v_c_upper(phase, i) = sqrt(2 * max(0,E_upper) / (Csm * N + eps0));
            v_c_lower(phase, i) = sqrt(2 * max(0,E_lower) / (Csm * N + eps0));
        end
        if ~showCapDrift && numSteps > 1
            v_c_upper(phase,:) = v_c_upper(phase,:) - mean(v_c_upper(phase,:)) + Vc_nom;
            v_c_lower(phase,:) = v_c_lower(phase,:) - mean(v_c_lower(phase,:)) + Vc_nom;
        end
    end
    results.smVoltageUpper = v_c_upper;
    results.smVoltageLower = v_c_lower;

    results.time = t; results.time_cap = t;
    if showCapDrift
        idx_short = 1:floor(0.1/Ts)+1;
        fieldsToTrim = {'gridVoltages', 'gridCurrents', 'upperArmVoltages', 'lowerArmVoltages', ...
                        'upperArmCurrents', 'lowerArmCurrents', 'phaseActivePower', 'upperArmPower', 'lowerArmPower'};
        for f_idx = 1:length(fieldsToTrim)
            results.(fieldsToTrim{f_idx}) = results.(fieldsToTrim{f_idx})(:, idx_short);
        end
        results.time = t(idx_short);
    end

    % ---- FIXED nameplate circle shown on PQ plane ----
    results.Prated_MVA_display = Prated_MVA;   % MW/MVAr radius equals nameplate MVA
    results.params = struct('powerRating', Prated_MVA, 'vacNominal', NaN);
end

function y = ternary(cond, a, b)
    if cond, y = a; else, y = b; end
end
