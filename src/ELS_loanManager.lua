-- Name: ELS_loanManager
-- Author: Chissel

ELS_loanManager = {}
ELS_loanManager.loans = {}

local ELS_loanManager_mt = Class(ELS_loanManager, AbstractManager)

function ELS_loanManager.new(customMt)
	local self = ELS_loanManager:superClass().new(customMt or ELS_loanManager_mt)

    self.loans = {}

	return self
end

function ELS_loanManager:loadMap()
    g_messageCenter:subscribe(MessageType.PERIOD_CHANGED, self.onPeriodChanged, self)
    g_messageCenter:subscribe(MessageType.YEAR_CHANGED, self.onYearChanged, self)
end

function ELS_loanManager:loadMapData(xmlFile)
    if g_currentMission:getIsServer() then
        g_els_loanManager.loanManagerProperties = ELS_loanManagerProperties.new(true, g_currentMission:getIsClient())
        g_els_loanManager.loanManagerProperties:register()
    end
end

function ELS_loanManager:setLoanInterestValue(value)
    self.loanManagerProperties.loanInterest = value
    self.loanManagerProperties:raiseDirtyFlags(self.loanManagerProperties.propertiesDirtyFlag)
    self.loanManagerProperties:raiseActive()
end

function ELS_loanManager:setMaxLoanDurationValue(value)
    self.loanManagerProperties.maxLoanDuration = value
    self.loanManagerProperties:raiseDirtyFlags(self.loanManagerProperties.propertiesDirtyFlag)
    self.loanManagerProperties:raiseActive()
end

function ELS_loanManager:setDynamicLoanInterest(value)
    self.loanManagerProperties.dynamicLoanInterest = value
    self.loanManagerProperties:raiseDirtyFlags(self.loanManagerProperties.propertiesDirtyFlag)
    self.loanManagerProperties:raiseActive()
end

function ELS_loanManager:setVehicleMortgageValue(value)
    self.loanManagerProperties.vehicleMortgagePercentage = value
    self.loanManagerProperties:raiseDirtyFlags(self.loanManagerProperties.propertiesDirtyFlag)
    self.loanManagerProperties:raiseActive()
end

function ELS_loanManager:setFarmlandMortgageValue(value)
    self.loanManagerProperties.farmlandMortgagePercentage = value
    self.loanManagerProperties:raiseDirtyFlags(self.loanManagerProperties.propertiesDirtyFlag)
    self.loanManagerProperties:raiseActive()
end

function ELS_loanManager:setMultipleSpecialRedemptionsAllowed(value)
    self.loanManagerProperties.multipleSpecialRedemptionsAllowed = value
    self.loanManagerProperties:raiseDirtyFlags(self.loanManagerProperties.propertiesDirtyFlag)
    self.loanManagerProperties:raiseActive()
end

function ELS_loanManager:setSpecialRedemptionPercentageForAnnuityLoans(value)
    self.loanManagerProperties.specialRedemptionPercentageForAnnuityLoans = value
    self.loanManagerProperties:raiseDirtyFlags(self.loanManagerProperties.propertiesDirtyFlag)
    self.loanManagerProperties:raiseActive()
end

function ELS_loanManager:paidOffLoans(farmId)
    local paidOffLoans = {}
    local allFarmLoans = self.loans[farmId] or {}

    for _, loan in pairs(allFarmLoans) do
        if loan.paidOff then
            if farmId == nil then
                table.insert(paidOffLoans, loan)
            else
                if loan.farmId == farmId then
                    table.insert(paidOffLoans, loan)
                end
            end
        end
    end

    return paidOffLoans
end

function ELS_loanManager:currentLoans(farmId)
    local currentLoans = {}
    local allFarmLoans = self.loans[farmId] or {}

    for _, loan in pairs(allFarmLoans) do
        if not loan.paidOff then
            if farmId == nil then
                table.insert(currentLoans, loan)
            else
                if loan.farmId == farmId then
                    table.insert(currentLoans, loan)
                end
            end
        end
    end

    return currentLoans
end

function ELS_loanManager:addLoan(loan)
    loan:register()
    local farmLoans = self.loans[loan.farmId] or {}
    table.insert(farmLoans, loan)
    self.loans[loan.farmId] = farmLoans

    self:addRemoveMoney(loan.amount, loan.farmId, MoneyType.LOAN)
end

function ELS_loanManager:addRemoveMoney(amount, farmId, moneyType)
    if moneyType == nil then
        moneyType = MoneyType.LOAN
        Logging.warning("No MoneyType given. Use LOAN as default.")
    end

    if g_currentMission:getIsServer() then
        g_currentMission:addMoneyChange(amount, farmId, moneyType, true)
        local farm = g_farmManager:getFarmById(farmId)
        if farm ~= nil then
            farm:changeBalance(amount, moneyType)
        end
    else
        g_client:getServerConnection():sendEvent(ELS_addRemoveMoneyEvent.new(amount, farmId, moneyType))
    end
end

function ELS_loanManager:specialRedemptionPayment(loan, amount)
    local value = amount

    if value >= loan.restAmount then
        value = loan.restAmount
        loan.restAmount = 0
        loan.restDuration = 0
        loan.paidOff = true
    else
        loan.restAmount = loan.restAmount - value
        -- Payment stays the same, term shortens; remaining term now includes future interest
        loan.restDuration = loan:calculateRemainingPeriods()
    end

    loan.specialRedemptionDone = true

    loan:raiseDirtyFlags(loan.loanDirtyFlag)
    loan:raiseActive()

    self:addRemoveMoney(-value, loan.farmId, MoneyType.LOAN)
end

function ELS_loanManager:maxLoanAmountForFarm(farmId)
    local farm = g_farmManager:getFarmById(farmId)

    -- Loan-to-value: lending value of the collateral less existing borrowing (counted once).
    -- Cash is not collateral, so it is not included (this also stops borrowed cash being borrowed against).
    local vehicleAmount = self:calculateVehicleAmount(farmId) * self.loanManagerProperties.vehicleMortgagePercentage
    local loanAmount = self:calculateLoanAmount(farmId)
    local farmlandAmount = self:calculateFarmlandAmount(farmId) * self.loanManagerProperties.farmlandMortgagePercentage

    local totalAmount = vehicleAmount + farmlandAmount - loanAmount
    return math.max(totalAmount, 0)
end

function ELS_loanManager:calculateVehicleAmount(farmId)
	local amount = 0

    for _, vehicle in ipairs(g_currentMission.vehicleSystem.vehicles) do
        if vehicle.ownerFarmId == farmId and vehicle.propertyState == VehiclePropertyState.OWNED and vehicle.getSellPrice ~= nil then
            amount = amount + vehicle:getSellPrice()
        end
    end

    return amount
end

function ELS_loanManager:calculateLoanAmount(farmId)
	local amount = 0
    local loans = self:currentLoans(farmId)

    for _, loan in pairs(loans) do
        if not loan.paidOff then
            amount = amount + loan.restAmount
        end
    end

    return amount
end

function ELS_loanManager:calculateFarmlandAmount(farmId)
	local amount = 0

    for _, farmland in pairs(g_farmlandManager:getFarmlands()) do
        if g_farmlandManager:getFarmlandOwner(farmland.id) == farmId then
            amount = amount + farmland.price
        end
    end

    return amount
end

-- Calculate loans on period change

function ELS_loanManager:onPeriodChanged()
    if not g_currentMission:getIsServer() then
        return
    end

    g_els_loanManager:collectLoanRate()
    g_els_loanManager:updateLoanInterestIfNeeded()
end

function ELS_loanManager:onYearChanged()
    if not g_currentMission:getIsServer() then
        return
    end

    g_els_loanManager:resetSpecialRedemptionDone()
end

function ELS_loanManager:updateLoanInterestIfNeeded()
    if not self.loanManagerProperties.dynamicLoanInterest then
        return
    end

    local downUp = math.random(1,3)

    if downUp == 1 then
        self.loanManagerProperties.loanInterest = self.loanManagerProperties.loanInterest + ELS_loanManagerProperties.loanInterestSteps

        if self.loanManagerProperties.loanInterest > ELS_loanManagerProperties.maxLoanInterest then
            self.loanManagerProperties.loanInterest = ELS_loanManagerProperties.maxLoanInterest
        end

        self.loanManagerProperties:raiseDirtyFlags(self.loanManagerProperties.propertiesDirtyFlag)
    elseif downUp == 2 then
        self.loanManagerProperties.loanInterest = self.loanManagerProperties.loanInterest - ELS_loanManagerProperties.loanInterestSteps

        if self.loanManagerProperties.loanInterest < ELS_loanManagerProperties.minLoanInterest then
            self.loanManagerProperties.loanInterest = ELS_loanManagerProperties.minLoanInterest
        end

        self.loanManagerProperties:raiseDirtyFlags(self.loanManagerProperties.propertiesDirtyFlag)
    end
end

function ELS_loanManager:collectLoanRate()
    for farmId, loans in pairs(self.loans) do
        self:collectLoanRateForFarm(farmId, loans)
    end
end

function ELS_loanManager:collectLoanRateForFarm(farmId, loans)
    for _, loan in pairs(loans) do
        if not loan.paidOff then
            local annuity = loan:calculateAnnuity()
            local interestPortion = loan:calculateInterestPortion()
            local repaymentPortion = annuity - interestPortion

            if repaymentPortion >= loan.restAmount - 0.5 then -- 0.5 tolerance absorbs floating-point residue on the final payment
                annuity = loan.restAmount + interestPortion
                repaymentPortion = loan.restAmount
                loan.restAmount = 0
                loan.restDuration = 0
                loan.paidOff = true
            else
                loan.restAmount = loan.restAmount - repaymentPortion
                loan.restDuration = loan:calculateRemainingPeriods()
            end

            loan:raiseDirtyFlags(loan.loanDirtyFlag)
            loan:raiseActive()

            self:addRemoveMoney(-repaymentPortion, farmId, MoneyType.LOAN)
            self:addRemoveMoney(-interestPortion, farmId, MoneyType.LOAN_INTEREST)
        end
    end
end

function ELS_loanManager:resetSpecialRedemptionDone()
    for farmId, loans in pairs(self.loans) do
        for _, loan in pairs(loans) do
            if not loan.paidOff then
                loan.specialRedemptionDone = false

                loan:raiseDirtyFlags(loan.loanDirtyFlag)
                loan:raiseActive()
            end
        end
    end
end

function ELS_loanManager:saveToXMLFile(missionInfo)
    local savegameDirectory = g_currentMission.missionInfo.savegameDirectory

    if savegameDirectory ~= nil then
        local saveGamePath = savegameDirectory.."/els_loans.xml"
        local key = "loans"
        local xmlFile = XMLFile.create("els_loans", saveGamePath, key)

        if xmlFile ~= nil then
            g_els_loanManager.loanManagerProperties:saveToXMLFile(xmlFile, key)

            local farmIndex = 0
            for farmId, farmLoans in pairs(g_els_loanManager.loans) do
                local farmKey = string.format(key..".farmId(%d)", farmIndex)
                xmlFile:setInt(farmKey.."#farmId", farmId)


                local loanIndex = 0
                for _, loan in pairs(farmLoans) do
                    local loanKey = string.format(farmKey..".loan(%d)", loanIndex)
                    loan:saveToXMLFile(xmlFile, loanKey)
                    loanIndex = loanIndex + 1
                end

                farmIndex = farmIndex + 1
            end

            xmlFile:save()
            xmlFile:delete()
        end
    end
end

function ELS_loanManager:loadFromXMLFile()
    local savegameDirectory = g_currentMission.missionInfo.savegameDirectory

    if savegameDirectory ~= nil then
        local filename = savegameDirectory.."/els_loans.xml"
        local key = "loans"
        local xmlFile = XMLFile.loadIfExists("els_loans", filename, key)

        if xmlFile ~= nil then
            g_els_loanManager.loanManagerProperties:loadFromXMLFile(xmlFile, key)

            local farmIndex = 0
            while true do
                local farmKey = string.format(key..".farmId(%d)", farmIndex)

                if not xmlFile:hasProperty(farmKey) then
                    break
                end

                local farmId = xmlFile:getInt(farmKey.."#farmId")

                local currentFarmLoans = {}
                local loanIndex = 0

                while true do
                    local loanKey = string.format(farmKey..".loan(%d)", loanIndex)

                    if not xmlFile:hasProperty(loanKey) then
                        break
                    end

                    local loan = ELS_loan.new(true, g_client ~= nil)
                    if not loan:loadFromXMLFile(xmlFile, loanKey) then
                        loan:delete()
                    else
                        loan:register()
                        table.insert(currentFarmLoans, loan)
                    end

                    loanIndex = loanIndex + 1
                end

                g_els_loanManager.loans[farmId] = currentFarmLoans
                farmIndex = farmIndex + 1
            end

            xmlFile:delete()
        end
    end
end

g_els_loanManager = ELS_loanManager.new()