-- Name: ELS_loan
-- Author: Chissel

ELS_loan = {}
local ELS_loan_mt = Class(ELS_loan, Object)

InitObjectClass(ELS_loan, "ELS_loan")

function ELS_loan.new(isServer, isClient, customMt)
    local self = Object.new(isServer, isClient, customMt or ELS_loan_mt)

	self.loanDirtyFlag = self:getNextDirtyFlag()

	return self
end

function ELS_loan:init(farmId, amount, interest, duration, paidOff, specialRedemptionDone)
    self.farmId = farmId
    self.amount = amount
    self.interest = interest
    self.duration = duration
    self.restDuration = duration * 12
    self.paidOff = paidOff or false
    self.restAmount = amount
    self.specialRedemptionDone = specialRedemptionDone or false
end

function ELS_loan:calculateTotalAmount()
    local annuity = self:calculateAnnuity()
    local currentRestAmount = self.restAmount
    local totalAmount = 0

    while true do
        local interestPortion = ((self.interest / 100) * currentRestAmount) / 12
        local repaymentPortion = annuity - interestPortion

        if repaymentPortion >= currentRestAmount - 0.5 or repaymentPortion <= 0 then
            totalAmount = totalAmount + currentRestAmount + interestPortion
            break
        else
            totalAmount = totalAmount + annuity
        end

        currentRestAmount = currentRestAmount - repaymentPortion
    end

    return totalAmount
end

-- Monthly payment, fixed at the start of the loan (as with a real fixed-rate annuity loan).
-- Uses the monthly rate (annual rate / 12) over the term in months, matching the
-- monthly interest charge in calculateInterestPortion, so the loan clears exactly on term.
function ELS_loan:calculateAnnuity()
    return self.amount * self:calculateAnnuityFactor()
end

function ELS_loan:calculateAnnuityFactor()
    local monthlyRate = (self.interest / 100) / 12
    local months = self.duration * 12

    if monthlyRate <= 0 then
        return 1 / months
    end

    local growth = (1 + monthlyRate)^months
    return (monthlyRate * growth) / (growth - 1)
end

-- Number of monthly payments still needed to clear the current balance at the
-- current payment, including future interest: n = -ln(1 - r*B/A) / ln(1 + r)
function ELS_loan:calculateRemainingPeriods()
    if self.restAmount <= 0 then
        return 0
    end

    local annuity = self:calculateAnnuity()
    local monthlyRate = (self.interest / 100) / 12

    if monthlyRate <= 0 then
        return math.ceil(self.restAmount / annuity - 1e-6)
    end

    local x = 1 - (monthlyRate * self.restAmount) / annuity
    if x <= 0 then
        return self.restDuration
    end

    local periods = -math.log(x) / math.log(1 + monthlyRate)
    return math.max(1, math.ceil(periods - 1e-6))
end

function ELS_loan:calculateInterestPortion()
    local interestPortion = ((self.interest / 100) * self.restAmount)
    return interestPortion / 12
end

function ELS_loan:loadFromXMLFile(xmlFile, key)
    self.farmId = xmlFile:getInt(key.."#farmId")
    self.amount = xmlFile:getInt(key.."#amount")
    self.interest = xmlFile:getFloat(key.."#interest")
    self.duration = xmlFile:getInt(key.."#duration")
    self.restDuration = xmlFile:getInt(key.."#restDuration")
    self.paidOff = xmlFile:getBool(key.."#paidOff")
    self.restAmount = xmlFile:getInt(key.."#restAmount")
    self.specialRedemptionDone = xmlFile:getBool(key.."#specialRedemptionDone")
    return true
end

function ELS_loan:saveToXMLFile(xmlFile, key)
    xmlFile:setInt(key.."#farmId", self.farmId)
    xmlFile:setInt(key.."#amount", self.amount)
    xmlFile:setFloat(key.."#interest", self.interest)
    xmlFile:setInt(key.."#duration", self.duration)
    xmlFile:setInt(key.."#restDuration", self.restDuration)
    xmlFile:setBool(key.."#paidOff", self.paidOff)
    xmlFile:setInt(key.."#restAmount", self.restAmount)
    xmlFile:setBool(key.."#specialRedemptionDone", self.specialRedemptionDone)
end

function ELS_loan:readStream(streamId, connection)
	ELS_loan:superClass().readStream(self, streamId, connection)

    self.farmId = streamReadInt32(streamId)
    self.amount = streamReadInt32(streamId)
    self.interest = streamReadFloat32(streamId)
    self.duration = streamReadInt32(streamId)
    self.restDuration = streamReadInt32(streamId)
    self.paidOff = streamReadBool(streamId)
    self.restAmount = streamReadInt32(streamId)
    self.specialRedemptionDone = streamReadBool(streamId)

    local farmLoans = g_els_loanManager.loans[self.farmId] or {}
    table.insert(farmLoans, self)
    g_els_loanManager.loans[self.farmId] = farmLoans
end

function ELS_loan:writeStream(streamId, connection)
	ELS_loan:superClass().writeStream(self, streamId, connection)

    streamWriteInt32(streamId, self.farmId)
    streamWriteInt32(streamId, self.amount)
    streamWriteFloat32(streamId, self.interest)
    streamWriteInt32(streamId, self.duration)
    streamWriteInt32(streamId, self.restDuration)
    streamWriteBool(streamId, self.paidOff)
    streamWriteInt32(streamId, self.restAmount)
    streamWriteBool(streamId, self.specialRedemptionDone)
end

function ELS_loan:readUpdateStream(streamId, timestamp, connection)
    ELS_loan:superClass().readUpdateStream(self, streamId, timestamp, connection)

    self.restDuration = streamReadInt32(streamId)
    self.paidOff = streamReadBool(streamId)
    self.restAmount = streamReadInt32(streamId)
    self.specialRedemptionDone = streamReadBool(streamId)
end

function ELS_loan:writeUpdateStream(streamId, connection, dirtyMask)
    ELS_loan:superClass().writeUpdateStream(self, streamId, connection, dirtyMask)

    streamWriteInt32(streamId, self.restDuration)
    streamWriteBool(streamId, self.paidOff)
    streamWriteInt32(streamId, self.restAmount)
    streamWriteBool(streamId, self.specialRedemptionDone)
end
